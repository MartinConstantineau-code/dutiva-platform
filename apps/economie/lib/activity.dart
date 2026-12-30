// Activity combines deterministic understanding, filtered stable history and
// contextual bucket management; the exact rules stay in the core.

import 'dart:async';

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'activity_filters.dart';
import 'ai_insight.dart';
import 'activity_intelligence.dart';
import 'ledger.dart';
import 'planning.dart';
import 'ui.dart';
import 'workspace.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key, required this.workspace, required this.aiSurfaceEnabled});

  final Workspace workspace;
  final bool aiSurfaceEnabled;

  @override
  Widget build(BuildContext context) => EconomiePage(
    title: EconomieCommon.activity,
    children: [
      const SizedBox(height: Space.md),
      FilledButton.icon(
        key: const ValueKey('activity-add-entry'),
        onPressed: workspace.activeAccounts.isEmpty
            ? null
            : () => showEntrySheet(context, workspace),
        icon: const Icon(LucideIcons.plus),
        label: Text(context.t(EconomieCommon.addEntry)),
      ),
      if (workspace.dueRecurringRules.isNotEmpty || workspace.recurringReviewItems.isNotEmpty) ...[
        const SizedBox(height: Space.xl),
        DueRecurringCard(workspace: workspace),
      ],
      const SizedBox(height: Space.xl),
      ActivityIntelligenceCard(workspace: workspace),
      const SizedBox(height: Space.xl),
      _TransactionHistory(workspace: workspace),
      const SizedBox(height: Space.xl),
      _BucketsCard(workspace: workspace),
      const SizedBox(height: Space.xl),
      RecurringCard(workspace: workspace),
      if (aiSurfaceEnabled) ...[
        const SizedBox(height: Space.xl),
        AiInsightCard(workspace: workspace),
      ],
    ],
  );
}

class _TransactionHistory extends StatefulWidget {
  const _TransactionHistory({required this.workspace});

  final Workspace workspace;

  @override
  State<_TransactionHistory> createState() => _TransactionHistoryState();
}

class _TransactionHistoryState extends State<_TransactionHistory> {
  List<TransactionRow> _rows = const [];
  String? _nextCursor;
  bool _loading = true;
  bool _failed = false;
  int _revisionSeen = -1;
  int _loadToken = 0;
  ActivityHistoryFilter _filter = const ActivityHistoryFilter();
  final TextEditingController _search = TextEditingController();
  Timer? _searchDebounce;

  bool get _hasQuery => _search.text.trim().isNotEmpty || _filter.activeCount > 0;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _revisionSeen = widget.workspace.revision;
    _load();
  }

  @override
  void didUpdateWidget(covariant _TransactionHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.workspace.revision != _revisionSeen) {
      _revisionSeen = widget.workspace.revision;
      _load();
    }
  }

  Future<void> _load({String? cursor}) async {
    final token = ++_loadToken;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final search = _search.text.trim();
      final page = await widget.workspace.core.transactionPage(
        TransactionPageInput(
          pageSize: 25,
          cursor: cursor,
          startOn: _filter.startOn,
          endOn: _filter.endOn,
          accountId: _filter.accountId,
          categoryId: _filter.categoryId,
          entryType: _filter.entryType,
          moodTag: _filter.moodTag,
          taxReview: _filter.taxReview,
          searchText: search.isEmpty ? null : search,
        ),
      );
      if (!mounted || token != _loadToken) return;
      setState(() {
        if (cursor == null) {
          _rows = page.rows;
        } else {
          final seen = _rows.map((row) => row.id).toSet();
          _rows = [
            ..._rows,
            for (final row in page.rows)
              if (!seen.contains(row.id)) row,
          ];
        }
        _nextCursor = page.nextCursor;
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

  void _searchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () => _load());
    setState(() {});
  }

  Future<void> _editFilters() async {
    final next = await showActivityFilterSheet(context, widget.workspace, _filter);
    if (!mounted || next == null) return;
    setState(() => _filter = next);
    await _load();
  }

  String _detail(BuildContext context, TransactionRow row) {
    final workspace = widget.workspace;
    final account = workspace.accountById(row.accountId);
    final category = workspace.categoryById(row.categoryId);
    final pieces = <String>[
      displayDate(context, row.occurredOn),
      if (row.entryType == EntryType.transfer) ...[
        if (account != null) account.name,
        '→',
        if (workspace.accountById(row.transferToAccountId) case final target?) target.name,
      ] else ...[
        if (account != null) account.name,
        if (category != null) categoryLabel(context, category),
      ],
      if (row.reconciliationAdjustment) context.t(EconomieCommon.reconciliationAdjustment),
    ];
    return pieces.where((piece) => piece.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) => EconomieCard(
    title: context.t(EconomieCommon.transactionHistory),
    child: Column(
      children: [
        TextField(
          key: const ValueKey('search-history'),
          controller: _search,
          decoration: InputDecoration(
            hintText: context.t(EconomieCommon.searchHistoryHint),
            prefixIcon: const Icon(LucideIcons.search, size: 18),
          ),
          textInputAction: TextInputAction.search,
          onChanged: _searchChanged,
        ),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('open-history-filters'),
              onPressed: _editFilters,
              icon: const Icon(LucideIcons.slidersHorizontal, size: 18),
              label: Text(context.t(EconomieCommon.filterHistory)),
            ),
            if (_filter.activeCount > 0)
              Quiet(
                context.tf(EconomieCommon.activeFilters, {
                  'count': sensitiveCount(context, _filter.activeCount),
                }),
              ),
          ],
        ),
        const SizedBox(height: Space.sm),
        if (_rows.isEmpty && _loading)
          const Padding(
            padding: EdgeInsets.all(Space.lg),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else if (_rows.isEmpty && _failed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Quiet(context.t(EconomieCommon.historyLoadFailed)),
              TextButton(
                key: const ValueKey('retry-history'),
                onPressed: () => _load(),
                child: Text(context.t(EconomieCommon.retry)),
              ),
            ],
          )
        else if (_rows.isEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _hasQuery
                    ? context.t(EconomieCommon.noMatchingEntries)
                    : context.t(EconomieCommon.noTransactionsYet),
              ),
              if (!_hasQuery) ...[
                const SizedBox(height: Space.sm),
                Quiet(context.t(EconomieCommon.noTransactionsBody)),
              ],
            ],
          )
        else ...[
          for (final row in _rows)
            ListTile(
              key: ValueKey('transaction-${row.id}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch (row.entryType) {
                EntryType.expense => LucideIcons.shoppingBag,
                EntryType.refund => LucideIcons.rotateCcw,
                EntryType.income => LucideIcons.arrowDownToLine,
                EntryType.transfer => LucideIcons.arrowRightLeft,
              }),
              title: Text(row.title),
              subtitle: Text(_detail(context, row)),
              trailing: Text(
                '${switch (row.entryType) {
                  EntryType.expense => '−',
                  .refund || EntryType.income => '+',
                  EntryType.transfer => '',
                }}${moneyText(context, row.amountMinor, row.currency)}',
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
              ),
              onTap: () => showEntrySheet(context, widget.workspace, row: row),
            ),
          if (_failed) ...[
            const SizedBox(height: Space.sm),
            Quiet(context.t(EconomieCommon.historyLoadFailed)),
          ],
          if (_nextCursor != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('load-more-history'),
                onPressed: _loading ? null : () => _load(cursor: _nextCursor),
                icon: _loading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.chevronDown),
                label: Text(context.t(EconomieCommon.loadMore)),
              ),
            ),
        ],
      ],
    ),
  );
}

class _BucketsCard extends StatelessWidget {
  const _BucketsCard({required this.workspace});

  final Workspace workspace;

  @override
  Widget build(BuildContext context) => EconomieCard(
    title: context.t(EconomieCommon.buckets),
    child: Column(
      children: [
        for (final category in workspace.manageableActiveCategories)
          ListTile(
            key: ValueKey('bucket-${category.id}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(categoryIcon(category.iconKey)),
            title: Text(categoryLabel(context, category)),
            subtitle: Text(
              budgetStatus(context, workspace.budgetByCategoryId(category.id), category.currency),
            ),
            trailing: IconButton(
              key: ValueKey('budget-limit-${category.id}'),
              tooltip: context.t(EconomieCommon.editMonthlyLimit),
              onPressed: () => showBudgetLimitSheet(context, workspace, category),
              icon: const Icon(LucideIcons.wallet),
            ),
            onTap: () => showBucketSheet(context, workspace, category: category),
          ),
        if (workspace.manageableArchivedCategories.isNotEmpty)
          for (final category in workspace.manageableArchivedCategories)
            ListTile(
              key: ValueKey('bucket-${category.id}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.archive),
              title: Text(categoryLabel(context, category)),
              subtitle: Text(context.t(EconomieCommon.archived)),
              onTap: () => showBucketSheet(context, workspace, category: category),
            ),
        Wrap(
          spacing: Space.sm,
          children: [
            TextButton.icon(
              key: const ValueKey('add-bucket'),
              onPressed: () => showBucketSheet(context, workspace),
              icon: const Icon(LucideIcons.plus),
              label: Text(context.t(EconomieCommon.addBucket)),
            ),
            TextButton.icon(
              key: const ValueKey('move-budget-room'),
              onPressed: workspace.manageableActiveCategories.length < 2
                  ? null
                  : () => showBudgetTransferSheet(context, workspace),
              icon: const Icon(LucideIcons.arrowRightLeft),
              label: Text(context.t(EconomieCommon.moveBudgetRoom)),
            ),
          ],
        ),
      ],
    ),
  );
}
