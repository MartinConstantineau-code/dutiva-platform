// Activity starts with exact recent entries plus contextual bucket management.
// Stable paging, search and intelligence arrive in their own Wave R1 slices.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ledger.dart';
import 'planning.dart';
import 'ui.dart';
import 'workspace.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key, required this.workspace});

  final Workspace workspace;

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
      _RecentEntries(workspace: workspace),
      const SizedBox(height: Space.xl),
      _BucketsCard(workspace: workspace),
      const SizedBox(height: Space.xl),
      RecurringCard(workspace: workspace),
    ],
  );
}

class _RecentEntries extends StatelessWidget {
  const _RecentEntries({required this.workspace});

  final Workspace workspace;

  String _detail(BuildContext context, TransactionRow row) {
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
    title: context.t(EconomieCommon.recentEntries),
    child: workspace.recentTransactions.isEmpty
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.t(EconomieCommon.noTransactionsYet)),
              const SizedBox(height: Space.sm),
              Quiet(context.t(EconomieCommon.noTransactionsBody)),
            ],
          )
        : Column(
            children: [
              for (final row in workspace.recentTransactions)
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
                  onTap: () => showEntrySheet(context, workspace, row: row),
                ),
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
