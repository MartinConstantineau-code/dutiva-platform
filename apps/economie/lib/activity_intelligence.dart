// Deterministic Activity intelligence: exact core facts beside clearly labelled
// arithmetic pace evidence. Flutter formats the report; it does not calculate it.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ledger_common.dart';
import 'ui.dart';
import 'workspace.dart';

class ActivityIntelligenceCard extends StatefulWidget {
  const ActivityIntelligenceCard({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<ActivityIntelligenceCard> createState() => _ActivityIntelligenceCardState();
}

class _ActivityIntelligenceCardState extends State<ActivityIntelligenceCard> {
  ActivitySummaryReport? _monthSummary;
  ActivitySummaryReport? _allSummary;
  ActivityPaceReport? _pace;
  bool _loading = true;
  bool _failed = false;
  int _revisionSeen = -1;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _revisionSeen = widget.workspace.revision;
    _load();
  }

  @override
  void didUpdateWidget(covariant ActivityIntelligenceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.workspace.revision != _revisionSeen) {
      _revisionSeen = widget.workspace.revision;
      _load();
    }
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    setState(() {
      _loading = _allSummary == null;
      _failed = false;
    });
    try {
      final workspace = widget.workspace;
      final today = workspace.todayIso;
      final month = workspace.currentMonth;
      final monthSummary = today == null || month == null
          ? null
          : await workspace.core.activitySummary(
              ActivitySummaryInput(startOn: '$month-01', endOn: today, currency: 'CAD'),
            );
      final allSummary = await workspace.core.activitySummary(
        const ActivitySummaryInput(currency: 'CAD'),
      );
      final timezone = await workspace.core.deviceTimezone();
      final pace = timezone == null || timezone.isEmpty
          ? null
          : await workspace.core.activityPace(
              ActivityPaceInput(
                nowMs: DateTime.now().millisecondsSinceEpoch,
                timezone: timezone,
                currency: 'CAD',
              ),
            );
      if (!mounted || token != _loadToken) return;
      setState(() {
        _monthSummary = monthSummary;
        _allSummary = allSummary;
        _pace = pace;
        _loading = false;
      });
    } on Object {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  String _bucketLabel(BuildContext context, String? id) {
    final category = widget.workspace.categoryById(id);
    return category == null
        ? context.t(EconomieCommon.uncategorized)
        : categoryLabel(context, category);
  }

  String _moodLabel(BuildContext context, String? mood) => switch (mood) {
    'planned' => context.t(EconomieCommon.moodPlanned),
    'essential' => context.t(EconomieCommon.moodEssential),
    'treat' => context.t(EconomieCommon.moodTreat),
    'impulse' => context.t(EconomieCommon.moodImpulse),
    _ => context.t(EconomieCommon.noFeelingRecorded),
  };

  void _showDetailedFacts(
    ActivitySummaryReport monthSummary,
    ActivitySummaryReport allSummary,
    ActivityPaceReport? pace,
  ) {
    showModalBottomSheet<void>(
      sheetAnimationStyle: motionStyle(context),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          Space.lg,
          0,
          Space.lg,
          Space.lg + MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                sheetContext.t(EconomieCommon.detailedFacts),
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: Space.md),
              _FactRow(
                label: sheetContext.t(EconomieCommon.spentLabel),
                value: moneyText(
                  sheetContext,
                  monthSummary.total.expenseMinor,
                  monthSummary.currency,
                ),
              ),
              _FactRow(
                label: sheetContext.t(EconomieCommon.refundsLabel),
                value: moneyText(
                  sheetContext,
                  monthSummary.total.refundMinor,
                  monthSummary.currency,
                ),
              ),
              if (monthSummary.buckets.isNotEmpty) ...[
                const SizedBox(height: Space.sm),
                Text(
                  sheetContext.t(EconomieCommon.topBucketsThisMonth),
                  style: Theme.of(sheetContext).textTheme.titleSmall,
                ),
                for (final row in monthSummary.buckets.take(5))
                  _FactRow(
                    key: ValueKey('fact-bucket-${row.categoryId ?? 'uncategorized'}'),
                    label: _bucketLabel(sheetContext, row.categoryId),
                    value: moneyText(sheetContext, row.netExpenseMinor, monthSummary.currency),
                  ),
              ],
              if (monthSummary.moods.isNotEmpty) ...[
                const SizedBox(height: Space.sm),
                Text(
                  sheetContext.t(EconomieCommon.spendingByFeeling),
                  style: Theme.of(sheetContext).textTheme.titleSmall,
                ),
                for (final row in monthSummary.moods.take(4))
                  _FactRow(
                    key: ValueKey('fact-mood-${row.moodTag ?? 'none'}'),
                    label: _moodLabel(sheetContext, row.moodTag),
                    value: moneyText(sheetContext, row.expenseMinor, monthSummary.currency),
                  ),
              ],
              if (allSummary.months.isNotEmpty) ...[
                const SizedBox(height: Space.sm),
                Text(
                  sheetContext.t(EconomieCommon.monthlyRecord),
                  style: Theme.of(sheetContext).textTheme.titleSmall,
                ),
                for (final row in allSummary.months.take(6))
                  _FactRow(
                    key: ValueKey('fact-month-${row.month}'),
                    label: row.month,
                    value: moneyText(sheetContext, row.netExpenseMinor, allSummary.currency),
                    detail: sheetContext.tf(EconomieCommon.entriesLabel, {
                      'count': sensitiveCount(sheetContext, row.transactionCount),
                    }),
                  ),
              ],
              if (pace != null && pace.buckets.isNotEmpty) ...[
                const SizedBox(height: Space.sm),
                for (final row in pace.buckets.take(5))
                  if (row.measure.currentTransactionCount > 0 ||
                      row.measure.previousTransactionCount > 0)
                    _FactRow(
                      key: ValueKey('pace-bucket-${row.categoryId ?? 'uncategorized'}'),
                      label: _bucketLabel(sheetContext, row.categoryId),
                      value: moneyText(
                        sheetContext,
                        row.measure.currentNetExpenseMinor,
                        pace.currency,
                      ),
                      detail: _signedMoney(sheetContext, row.measure.netChangeMinor, pace.currency),
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final monthSummary = _monthSummary;
    final allSummary = _allSummary;
    final pace = _pace;
    final focus = AccessScope.of(context).focusMode;
    final hasNoFacts =
        !_loading &&
        !_failed &&
        (monthSummary == null || allSummary == null || allSummary.months.isEmpty);
    if (hasNoFacts) return const SizedBox.shrink();
    return EconomieCard(
      title: context.t(EconomieCommon.activityFacts),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading && monthSummary == null)
            const Padding(
              padding: EdgeInsets.all(Space.lg),
              child: Center(child: CircularProgressIndicator.adaptive()),
            )
          else if (_failed)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Quiet(context.t(EconomieCommon.activityFactsFailed)),
                TextButton(
                  key: const ValueKey('retry-activity-facts'),
                  onPressed: _load,
                  child: Text(context.t(EconomieCommon.retry)),
                ),
              ],
            )
          else if (monthSummary == null || allSummary == null || allSummary.months.isEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.t(EconomieCommon.noActivityFactsYet)),
                const SizedBox(height: Space.sm),
                Quiet(context.t(EconomieCommon.noActivityFactsBody)),
              ],
            )
          else ...[
            Text(
              context.t(EconomieCommon.thisMonth),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                _FactChip(
                  key: const ValueKey('fact-net-chip'),
                  label:
                      '${context.t(EconomieCommon.netSpendingLabel)}: '
                      '${moneyText(context, monthSummary.total.netExpenseMinor, monthSummary.currency)}',
                  strong: true,
                ),
                _FactChip(
                  label:
                      '${context.t(EconomieCommon.incomeLabel)}: '
                      '${moneyText(context, monthSummary.total.incomeMinor, monthSummary.currency)}',
                ),
                _FactChip(
                  label: context.tf(EconomieCommon.entriesLabel, {
                    'count': sensitiveCount(context, monthSummary.total.transactionCount),
                  }),
                ),
              ],
            ),
            if (!focus &&
                pace != null &&
                (pace.total.currentTransactionCount > 0 ||
                    pace.total.previousTransactionCount > 0)) ...[
              const SizedBox(height: Space.lg),
              Row(
                children: [
                  Icon(LucideIcons.trendingUp, size: 18, color: EconomieTokens.of(context).text2),
                  const SizedBox(width: Space.xs),
                  Text(
                    context.t(EconomieCommon.paceTitle),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text(
                context.tf(EconomieCommon.paceCurrentBody, {
                  'current': moneyText(context, pace.total.currentNetExpenseMinor, pace.currency),
                  'previous': moneyText(context, pace.total.previousNetExpenseMinor, pace.currency),
                  'days': sensitiveCount(context, pace.elapsedDays),
                }),
              ),
              const SizedBox(height: Space.sm),
              Quiet(
                context.tf(EconomieCommon.paceProjectedBody, {
                  'amount': moneyText(
                    context,
                    pace.total.projectedMonthNetExpenseMinor,
                    pace.currency,
                  ),
                }),
              ),
              const SizedBox(height: Space.sm),
              Quiet(
                context.tf(EconomieCommon.paceEvidenceBody, {
                  'currentStart': displayDate(context, pace.currentStartOn),
                  'currentEnd': displayDate(context, pace.currentEndOn),
                  'previousStart': displayDate(context, pace.previousStartOn),
                  'previousEnd': displayDate(context, pace.previousEndOn),
                }),
              ),
            ],
            if (!focus) ...[
              const SizedBox(height: Space.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('open-activity-detailed-facts'),
                  onPressed: () => _showDetailedFacts(monthSummary, allSummary, pace),
                  icon: const Icon(LucideIcons.chartNoAxesColumn, size: 18),
                  label: Text(context.t(EconomieCommon.detailedFacts)),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

String _signedMoney(BuildContext context, int minor, String currency) =>
    minor > 0 ? '+${moneyText(context, minor, currency)}' : moneyText(context, minor, currency);

class _FactChip extends StatelessWidget {
  const _FactChip({super.key, required this.label, this.strong = false});

  final String label;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
    decoration: BoxDecoration(
      color: EconomieTokens.of(context).raised,
      borderRadius: BorderRadius.circular(Radii.pill),
      border: Border.all(color: EconomieTokens.of(context).line),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

class _FactRow extends StatelessWidget {
  const _FactRow({super.key, required this.label, required this.value, this.detail});

  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final amount = Text(
      value,
      style: const TextStyle(
        fontWeight: FontWeight.w500,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
    final row = Row(
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: Space.sm),
        amount,
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: detail == null
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                Padding(
                  padding: const EdgeInsets.only(left: Space.lg),
                  child: Quiet(detail!),
                ),
              ],
            ),
    );
  }
}
