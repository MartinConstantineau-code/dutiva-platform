// The portfolio's value, its trend, the holdings and what changed
// overnight (phase 1 of docs/plans/invest-native.md; D20 and D21 in the
// Invest repo's docs/EXPERIENCE.md). Everything here is the core's: the
// marked book, the server's daily values and the percentages arrive
// computed; these widgets only say them. On a day the steadying rules hide
// amounts, every amount reads "Amount hidden" and the percentages stay.

import 'dart:math' as math;

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'amounts.dart';
import 'sections.dart';
import 'book.dart';
import 'calls_screen.dart';
import 'settings.dart';
import 'strings.dart';

/// An arrow for a direction, never a colour (D20).
Widget? _arrow(String direction, Color color) => switch (direction) {
  'up' => Icon(LucideIcons.arrowUp, size: 14, color: color),
  'down' => Icon(LucideIcons.arrowDown, size: 14, color: color),
  _ => null,
};

/// `up 2.3%` or `down 2.3%`; a change under 0.05 % reads `up 0.0%`, as
/// the web app says it.
String _signedWords(BuildContext context, ValueChange c) => context.tf(
  c.direction == 'down' ? InvestPortfolio.down : InvestPortfolio.up,
  {'pct': formatPct(c.pct, french: context.isFrench)},
);

/// "Since Oct 22, 2026: up 5.3%." with the index's line after it.
String sinceLine(BuildContext context, ValueTrend trend) {
  final over = trend.over;
  if (over == null) return '';
  final line = context.tf(InvestPortfolio.since, {
    'day': formatDay(trend.points.first.day, french: context.isFrench),
    'change': _signedWords(context, over),
  });
  final index = trend.index;
  if (index == null) return line;
  return '$line ${context.tf(InvestPortfolio.index, {'change': _signedWords(context, index)})}';
}

TextStyle _big(BuildContext context, Book book) {
  final t = DutivaTokens.of(context);
  return book.amountsHidden
      ? TextStyle(color: t.text2, fontStyle: FontStyle.italic, fontSize: TypeScale.title)
      : dataStyle(size: TypeScale.hero, weight: FontWeight.w600, color: t.text1);
}

Widget _kicker(BuildContext context, Msg msg) {
  final t = DutivaTokens.of(context);
  return Text(context.t(msg), style: TextStyle(color: t.text2));
}

/// Today's portfolio value: the server's latest daily value, its change
/// since the check before, and the trend (D20).
class TodayWorth extends StatelessWidget {
  const TodayWorth({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final trend = book.trend;
    final latest = trend?.latest;
    final since = trend?.sinceLast;
    return Card(
      key: const ValueKey('today-worth'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kicker(context, InvestPortfolio.value),
            const SizedBox(height: Space.xs),
            Text(
              latest == null ? '—' : shownMoney(context, book, latest, trend!.currency ?? 'CAD'),
              style: _big(context, book),
            ),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                if (since != null) ?_arrow(since.direction, t.text2),
                if (since != null && since.direction != 'flat') const SizedBox(width: Space.xs),
                Flexible(
                  child: Text(
                    latest == null
                        ? context.t(
                            (book.portfolio?.holdings.isEmpty ?? true)
                                ? InvestPortfolio.noMarks
                                : InvestPortfolio.noValue,
                          )
                        : since == null
                        ? context.t(InvestPortfolio.trackOne)
                        : switch (since.direction) {
                            'up' => context.tf(InvestPortfolio.upSinceLast, {
                              'pct': formatPct(since.pct, french: context.isFrench),
                            }),
                            'down' => context.tf(InvestPortfolio.downSinceLast, {
                              'pct': formatPct(since.pct, french: context.isFrench),
                            }),
                            _ => context.t(InvestPortfolio.flatSinceLast),
                          },
                    style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                  ),
                ),
              ],
            ),
            if (trend != null && trend.points.length >= 2) ...[
              const SizedBox(height: Space.lg),
              TrendChart(book: book, trend: trend),
              const SizedBox(height: Space.sm),
              Text(
                sinceLine(context, trend),
                style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Portfolio's top (D21): the book's value now, against what was paid,
/// cash said apart, and the trend over the daily checks with the market
/// index in words.
class PortfolioHero extends StatelessWidget {
  const PortfolioHero({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final p = book.portfolio;
    if (p == null) return const SizedBox.shrink();
    final trend = book.longTrend;
    final base = p.baseCurrency;
    final vs = p.vsPaid;
    final paid = p.paid;
    final small = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall);
    final cash = p.cash;
    return Card(
      key: const ValueKey('portfolio-hero'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kicker(context, InvestPortfolio.value),
            const SizedBox(height: Space.xs),
            Text(
              p.total == null ? '—' : shownMoney(context, book, p.total!, base),
              style: _big(context, book),
            ),
            const SizedBox(height: Space.sm),
            if (p.total == null)
              Text(context.t(InvestPortfolio.noTotal), style: small)
            else if (vs != null && paid != null)
              Row(
                children: [
                  ?_arrow(vs.direction, t.text2),
                  if (vs.direction != 'flat') const SizedBox(width: Space.xs),
                  Flexible(
                    child: Text(
                      context.tf(
                        switch (vs.direction) {
                          'up' => InvestPortfolio.vsPaidUp,
                          'down' => InvestPortfolio.vsPaidDown,
                          _ => InvestPortfolio.vsPaidFlat,
                        },
                        {
                          'pct': formatPct(vs.pct, french: context.isFrench),
                          'paid': shownMoney(context, book, paid, base),
                        },
                      ),
                      style: small,
                    ),
                  ),
                ],
              ),
            // Cash is part of the total but was never paid for: said apart.
            if (p.total != null && cash != null && !_isZero(cash))
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  context.tf(InvestPortfolio.plusCash, {
                    'cash': shownMoney(context, book, cash, base),
                  }),
                  style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                ),
              ),
            if (trend != null && trend.points.length >= 2) ...[
              const SizedBox(height: Space.lg),
              TrendChart(book: book, trend: trend),
              const SizedBox(height: Space.sm),
              Text(sinceLine(context, trend), style: small),
            ] else if (p.readAt != null) ...[
              const SizedBox(height: Space.md),
              Text(
                context.t(
                  (trend?.points.length ?? 0) == 1
                      ? InvestPortfolio.trackOne
                      : InvestPortfolio.trackEmpty,
                ),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ],
            if (p.pricesAt != null) ...[
              const SizedBox(height: Space.sm),
              Text(
                context.tf(InvestPortfolio.pricesChecked, {
                  'when': formatWhen(p.pricesAt!, french: context.isFrench),
                }),
                style: TextStyle(color: t.text3, fontSize: TypeScale.label),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

bool _isZero(String amount) => !amount.contains(RegExp('[1-9]'));

/// Every holding, biggest share first (D21), as a bounded set of
/// self-contained cards.
class HoldingsCard extends StatelessWidget {
  const HoldingsCard({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final p = book.portfolio;
    if (p == null || p.holdings.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const ValueKey('holdings'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.t(InvestPortfolio.holdings),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('holding-display-button'),
                    tooltip: context.t(S.displayPreferences),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(LucideIcons.slidersHorizontal, size: 18, color: t.text2),
                    onPressed: () => _openHoldingDisplayPreferences(
                      context,
                      book: book,
                      holding: p.holdings.first,
                      base: p.baseCurrency,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
            // Bounded: the first few positions scan, the rest sit behind
            // a counted line — the inventory never becomes the page.
            CappedList(
              key: const ValueKey('holdings-cap'),
              count: p.holdings.length,
              cap: 3,
              showAllLabel: () => cappedShowAll(context, p.holdings.length),
              showFewerLabel: context.t(InvestCommon.showFewer),
              row: (i) => Padding(
                padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.sm),
                child: _HoldingRow(book: book, holding: p.holdings[i], base: p.baseCurrency),
              ),
            ),
            if (p.unconverted.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
                child: Text(
                  '${context.t(investErrorMessage('fx_missing'))} ${p.unconverted.join(', ')}',
                  style: TextStyle(color: t.warn, fontSize: TypeScale.bodySmall),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openHoldingDisplayPreferences(
  BuildContext context, {
  required Book book,
  required Holding holding,
  required String base,
}) {
  final panel = _HoldingDisplayPanel(book: book, holding: holding, base: base);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(child: panel),
        ),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SingleChildScrollView(child: panel),
  );
}

/// Display controls beside the card they reshape, so a change is seen
/// before the sheet closes rather than discovered somewhere else.
class _HoldingDisplayPanel extends StatelessWidget {
  const _HoldingDisplayPanel({required this.book, required this.holding, required this.base});

  final Book book;
  final Holding holding;
  final String base;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(S.displayPreferences), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.lg),
            HoldingDisplayControls(prefs: PrefsScope.of(context), showTitle: false),
            Divider(height: Space.xl, color: t.line),
            Text(context.t(S.livePreview), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
            _HoldingRow(book: book, holding: holding, base: base, interactive: false),
          ],
        ),
      ),
    );
  }
}

String _signedPct(BuildContext context, ValueChange change) => change.direction == 'flat'
    ? formatPct('0.0', french: context.isFrench)
    : '${change.direction == 'up' ? '+' : '−'}${formatPct(change.pct, french: context.isFrench)}';

String? _performanceLine(
  BuildContext context,
  Book book,
  Holding h,
  String base, {
  required bool amount,
}) {
  final parts = [
    if (h.gainChange != null) _signedPct(context, h.gainChange!),
    if (amount && h.gain != null && !book.amountsHidden)
      formatMoney(h.gain!, base, french: context.isFrench),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

double _shareProgress(String? pct) {
  final value = double.tryParse(pct ?? '');
  if (value == null) return 0;
  return (value / 100).clamp(0.0, 1.0).toDouble();
}

Msg _priceSource(Holding h) => switch (h.priceSource) {
  'last_price' => InvestPortfolio.fromLastTrade,
  'avg_cost' => InvestPortfolio.fromPaid,
  _ => InvestPortfolio.livePrice,
};

/// One holding as one predictable component: identity, value and
/// performance, allocation, then the server's stance. The overview can be
/// reduced; the details sheet keeps the hidden facts available.
class _HoldingRow extends StatelessWidget {
  const _HoldingRow({
    required this.book,
    required this.holding,
    required this.base,
    this.interactive = true,
  });
  final Book book;
  final Holding holding;
  final String base;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final prefs = PrefsScope.of(context);
    final h = holding;
    final density = prefs.holdingsDensity;
    final detailed = density == HoldingDensity.detailed;
    final comfortable = density != HoldingDensity.focus;
    final value = h.value;
    final gc = h.gainChange;
    final changeColor = switch (gc?.direction) {
      'up' => t.pos,
      'down' => t.neg,
      _ => t.text2,
    };
    final performance = _performanceLine(context, book, h, base, amount: comfortable);
    final showAllocation = prefs.holdingAllocation && comfortable;
    final call = callFor(book, h.assetClass, h.symbol);
    final label = TextStyle(color: t.text3, fontSize: TypeScale.label);

    return Card(
      color: t.raised,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: interactive ? ValueKey('holding-${h.symbol}') : null,
        onTap: interactive
            ? () => _openHoldingDetails(context, book: book, holding: h, base: base)
            : null,
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          h.symbol,
                          style: const TextStyle(
                            fontSize: TypeScale.title,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (comfortable && h.name != h.symbol)
                          Text(
                            h.name,
                            style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                          ),
                      ],
                    ),
                  ),
                  Icon(LucideIcons.chevronRight, size: 18, color: t.text3),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text(
                value == null ? '—' : shownMoney(context, book, value, base),
                style: dataStyle(size: TypeScale.input, weight: FontWeight.w600, color: t.text1),
              ),
              if (prefs.holdingPerformance && performance != null) ...[
                const SizedBox(height: Space.xs),
                Row(
                  children: [
                    if (gc != null) ?_arrow(gc.direction, changeColor),
                    if (gc != null && gc.direction != 'flat') const SizedBox(width: Space.xs),
                    Flexible(
                      child: Text(
                        performance,
                        style: dataStyle(size: TypeScale.bodySmall, color: changeColor),
                      ),
                    ),
                  ],
                ),
              ],
              if (showAllocation) ...[
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.t(InvestPortfolio.portfolioWeight),
                        style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                      ),
                    ),
                    Text(
                      h.sharePct == null ? '—' : formatPct(h.sharePct!, french: context.isFrench),
                      style: dataStyle(size: TypeScale.bodySmall, color: t.text1),
                    ),
                  ],
                ),
                const SizedBox(height: Space.xs),
                ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  child: ExcludeSemantics(
                    child: LinearProgressIndicator(
                      value: _shareProgress(h.sharePct),
                      minHeight: 4,
                      backgroundColor: t.signalSoft,
                      valueColor: AlwaysStoppedAnimation(t.signal),
                    ),
                  ),
                ),
                if (detailed && h.targetPct != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(
                      '${context.t(InvestPortfolio.target)} ${formatPct(h.targetPct!, french: context.isFrench)}',
                      style: label,
                    ),
                  ),
              ],
              if (detailed) ...[
                const SizedBox(height: Space.md),
                _DetailLine(
                  label: context.t(InvestPortfolio.costBasis),
                  value: h.cost == null ? '—' : shownMoney(context, book, h.cost!, base),
                ),
                _DetailLine(label: context.t(InvestPortfolio.quantity), value: h.quantity),
                _DetailLine(label: context.t(InvestCallCopy.account), value: h.accountName),
                _DetailLine(label: context.t(InvestPortfolio.amountsIn), value: base),
                _DetailLine(
                  label: context.t(InvestPortfolio.priceSource),
                  value: context.t(_priceSource(h)),
                ),
              ],
              if (prefs.holdingGuidance) ...[
                Divider(height: Space.xl, color: t.line),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons.circleDashed,
                            size: 15,
                            color: call == null ? t.text3 : t.signal,
                          ),
                          const SizedBox(width: Space.xs),
                          Flexible(
                            child: Text(
                              call == null
                                  ? context.t(InvestPortfolio.noLiveCall)
                                  : context.t(investCallStance(call.stance)),
                              style: TextStyle(
                                color: call == null ? t.text3 : t.text1,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (call != null) ...[
                      const SizedBox(width: Space.sm),
                      Flexible(
                        flex: 2,
                        child: InkWell(
                          key: interactive ? ValueKey('holding-reasoning-${h.symbol}') : null,
                          borderRadius: BorderRadius.circular(Radii.control),
                          onTap: interactive
                              ? () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CallsScreen(book: book, focusSymbol: h.symbol),
                                  ),
                                )
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.xs,
                              vertical: Space.xs,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: Text(
                                    context.t(InvestPortfolio.viewReasoning),
                                    textAlign: TextAlign.end,
                                    style: TextStyle(color: t.signal, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Icon(LucideIcons.chevronRight, size: 16, color: t.signal),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _openHoldingDetails(
  BuildContext context, {
  required Book book,
  required Holding holding,
  required String base,
}) {
  final parentNavigator = Navigator.of(context);
  final panel = _HoldingDetails(
    book: book,
    holding: holding,
    base: base,
    parentNavigator: parentNavigator,
  );
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(child: panel),
        ),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SingleChildScrollView(child: panel),
  );
}

class _HoldingDetails extends StatelessWidget {
  const _HoldingDetails({
    required this.book,
    required this.holding,
    required this.base,
    required this.parentNavigator,
  });

  final Book book;
  final Holding holding;
  final String base;
  final NavigatorState parentNavigator;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final h = holding;
    final call = callFor(book, h.assetClass, h.symbol);
    final performance = _performanceLine(context, book, h, base, amount: true) ?? '—';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(h.symbol, style: Theme.of(context).textTheme.titleLarge),
            if (h.name != h.symbol) Text(h.name, style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.lg),
            _DetailLine(
              label: context.t(InvestPortfolio.value),
              value: h.value == null ? '—' : shownMoney(context, book, h.value!, base),
            ),
            _DetailLine(label: context.t(InvestPortfolio.performance), value: performance),
            _DetailLine(
              label: context.t(InvestPortfolio.costBasis),
              value: h.cost == null ? '—' : shownMoney(context, book, h.cost!, base),
            ),
            _DetailLine(
              label: context.t(InvestPortfolio.portfolioWeight),
              value: h.sharePct == null ? '—' : formatPct(h.sharePct!, french: context.isFrench),
            ),
            if (h.targetPct != null)
              _DetailLine(
                label: context.t(InvestPortfolio.target),
                value: formatPct(h.targetPct!, french: context.isFrench),
              ),
            _DetailLine(label: context.t(InvestPortfolio.quantity), value: h.quantity),
            _DetailLine(label: context.t(InvestCallCopy.account), value: h.accountName),
            _DetailLine(label: context.t(InvestPortfolio.amountsIn), value: base),
            _DetailLine(
              label: context.t(InvestPortfolio.priceSource),
              value: context.t(_priceSource(h)),
            ),
            _DetailLine(
              label: context.t(InvestCallCopy.title),
              value: call == null
                  ? context.t(InvestPortfolio.noLiveCall)
                  : context.t(investCallStance(call.stance)),
            ),
            if (call != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    parentNavigator.push(
                      MaterialPageRoute<void>(
                        builder: (_) => CallsScreen(book: book, focusSymbol: h.symbol),
                      ),
                    );
                  },
                  child: Text(context.t(InvestPortfolio.viewReasoning)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: t.text2)),
          ),
          const SizedBox(width: Space.md),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: dataStyle(size: TypeScale.bodySmall, color: t.text1),
            ),
          ),
        ],
      ),
    );
  }
}

/// What changed overnight: the daily check's new insights, at most five,
/// and then the list ends. Nothing new is one quiet line, not a card.
class OvernightCard extends StatelessWidget {
  const OvernightCard({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final items = book.overnightIn(french: context.isFrench);
    if (book.portfolio?.readAt == null) return const SizedBox.shrink();
    if (items.isEmpty) {
      final none = context.t(InvestPortfolio.changedNone);
      return Padding(
        key: const ValueKey('overnight-none'),
        padding: const EdgeInsets.only(top: Space.lg),
        child: Text(
          '${context.t(InvestPortfolio.changed)}: ${none[0].toLowerCase()}${none.substring(1)}',
          style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
        ),
      );
    }
    return Card(
      key: const ValueKey('overnight'),
      margin: const EdgeInsets.only(top: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(InvestPortfolio.changed),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.sm),
            // Bounded: the newest few, the rest behind a count — a busy
            // night never pushes Today into an endless scroll.
            CappedList(
              key: const ValueKey('overnight-cap'),
              count: items.length,
              cap: 3,
              showAllLabel: () => cappedShowAll(context, items.length),
              showFewerLabel: context.t(InvestCommon.showFewer),
              row: (i) => Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Text(
                  items[i].text,
                  style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall, height: 1.4),
                ),
              ),
            ),
            Text(
              context.t(S.caughtUp),
              style: TextStyle(color: t.text3, fontSize: TypeScale.label),
            ),
          ],
        ),
      ),
    );
  }
}

/// The book's value over the daily checks (D21): one quiet line, no fill,
/// the latest check in the accent, an honest scale (the height never
/// spans less than a tenth of the value), low and high labelled. Screen
/// readers hear the range in words.
class TrendChart extends StatelessWidget {
  const TrendChart({super.key, required this.book, required this.trend});
  final Book book;
  final ValueTrend trend;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final points = trend.points;
    final values = [for (final p in points) double.tryParse(p.value) ?? 0];
    var lowIndex = 0;
    var highIndex = 0;
    for (var i = 1; i < values.length; i++) {
      if (values[i] < values[lowIndex]) lowIndex = i;
      if (values[i] > values[highIndex]) highIndex = i;
    }
    final ccy = trend.currency ?? 'CAD';
    String money(String v) => shownMoney(context, book, v, ccy);
    final aria = context.tf(InvestCommon.trendAria, {
      'n': '${points.length}',
      'from': money(points.first.value),
      'to': money(points.last.value),
    });
    return Semantics(
      label: aria,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 96,
            width: double.infinity,
            child: CustomPaint(
              painter: _TrendPainter(values: values, line: t.text2, latest: t.signal),
            ),
          ),
          if (!book.amountsHidden) ...[
            const SizedBox(height: Space.xs),
            Text(
              context.tf(InvestCommon.trendRange, {
                'low': money(points[lowIndex].value),
                'high': money(points[highIndex].value),
              }),
              style: dataStyle(size: TypeScale.label, color: t.text3),
            ),
          ],
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({required this.values, required this.line, required this.latest});
  final List<double> values;
  final Color line;
  final Color latest;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce(math.min);
    final hi = values.reduce(math.max);
    // Honest scale: a small move never fills the whole height.
    final span = math.max(hi - lo, hi.abs() * 0.1);
    final pad = (span - (hi - lo)) / 2;
    final bottom = lo - pad;
    final range = span == 0 ? 1.0 : span;
    const inset = 4.0;
    final h = size.height - inset * 2;
    Offset at(int i) =>
        Offset(size.width * i / (values.length - 1), inset + h - (values[i] - bottom) / range * h);
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
    canvas.drawCircle(at(values.length - 1), 4, Paint()..color = latest);
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.values != values || old.line != line || old.latest != latest;
}
