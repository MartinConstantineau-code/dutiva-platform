// Recurring-rule management and member review. Exact cadence, occurrence
// closure and automatic logging remain deterministic Rust core behavior.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ledger_common.dart';
import 'operation.dart';
import 'planning_common.dart';
import 'ui.dart';
import 'workspace.dart';

String recurringReviewReason(BuildContext context, String reason) => switch (reason) {
  'account_not_found' => context.t(EconomieCommon.reviewAccountMissing),
  'account_archived' => context.t(EconomieCommon.reviewAccountArchived),
  'category_not_found' => context.t(EconomieCommon.reviewBucketMissing),
  'category_archived' => context.t(EconomieCommon.reviewBucketArchived),
  'currency_mismatch' => context.t(EconomieCommon.reviewCurrencyMismatch),
  'reconciliation_order_ambiguous' => context.t(EconomieCommon.reviewOrderingAmbiguous),
  'balance_out_of_bounds' => context.t(EconomieCommon.reviewBalanceOutOfBounds),
  _ => context.t(EconomieCommon.reviewDependencyHint),
};

/// The prominent review card for exact recurring occurrences already due.
class DueRecurringCard extends StatelessWidget {
  const DueRecurringCard({super.key, required this.workspace});

  final Workspace workspace;

  RecurringReviewItem? _reviewFor(RecurringRuleRow rule) {
    for (final item in workspace.recurringReviewItems) {
      if (item.ruleId == rule.id && item.periodKey == rule.nextDueOn) return item;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => EconomieCard(
    title: context.t(EconomieCommon.dueNow),
    body: context.t(EconomieCommon.dueReviewBody),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in workspace.recurringReviewItems)
          if (workspace.recurringRuleById(item.ruleId) case final rule?)
            DueOccurrenceTile(
              key: ValueKey('review-${item.ruleId}-${item.periodKey}'),
              workspace: workspace,
              rule: rule,
              periodKey: item.periodKey,
              review: item,
            ),
        for (final rule in workspace.dueRecurringRules)
          if (workspace.recurringReviewItems.every(
            (item) => item.ruleId != rule.id || item.periodKey != rule.nextDueOn,
          ))
            DueOccurrenceTile(
              key: ValueKey('due-${rule.id}-${rule.nextDueOn}'),
              workspace: workspace,
              rule: rule,
              periodKey: rule.nextDueOn,
              review: _reviewFor(rule),
            ),
      ],
    ),
  );
}

/// The Activity card for recurring automation and future rule management.
class RecurringCard extends StatelessWidget {
  const RecurringCard({super.key, required this.workspace});

  final Workspace workspace;

  String _detail(BuildContext context, RecurringRuleRow rule) {
    final account = workspace.accountById(rule.accountId);
    final category = workspace.categoryById(rule.categoryId);
    return [
      context.t(cadenceText(rule.cadence)),
      '${context.t(EconomieCommon.nextDue)} ${displayDate(context, rule.nextDueOn)}',
      if (account != null) account.name,
      if (category != null) categoryLabel(context, category),
      if (!rule.active)
        context.t(EconomieCommon.paused)
      else
        context.t(rule.automationEnabled ? EconomieCommon.automatic : EconomieCommon.manualReview),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => EconomieCard(
    title: context.t(EconomieCommon.recurringItems),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (workspace.recurringRules.isEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.t(EconomieCommon.noRecurringYet)),
              const SizedBox(height: Space.sm),
              Quiet(context.t(EconomieCommon.noRecurringBody)),
            ],
          )
        else ...[
          for (final rule in workspace.activeRecurringRules)
            ListTile(
              key: ValueKey('recurring-${rule.id}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch (rule.entryType) {
                EntryType.expense => LucideIcons.shoppingBag,
                EntryType.refund => LucideIcons.rotateCcw,
                EntryType.income => LucideIcons.arrowDownToLine,
                EntryType.transfer => LucideIcons.arrowRightLeft,
              }),
              title: Text(rule.title),
              subtitle: Text(_detail(context, rule)),
              trailing: Text(
                moneyText(context, rule.amountMinor, rule.currency),
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
              ),
              onTap: () => showRecurringSheet(context, workspace, rule: rule),
            ),
          for (final rule in workspace.archivedRecurringRules)
            ListTile(
              key: ValueKey('recurring-${rule.id}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.archive),
              title: Text(rule.title),
              subtitle: Text(context.t(EconomieCommon.archived)),
              onTap: () => showRecurringSheet(context, workspace, rule: rule),
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('add-recurring'),
            onPressed: () => showRecurringSheet(context, workspace),
            icon: const Icon(LucideIcons.plus),
            label: Text(context.t(EconomieCommon.addRecurring)),
          ),
        ),
      ],
    ),
  );
}

/// One exact due occurrence awaiting a member decision.
class DueOccurrenceTile extends StatefulWidget {
  const DueOccurrenceTile({
    super.key,
    required this.workspace,
    required this.rule,
    required this.periodKey,
    this.review,
  });

  final Workspace workspace;
  final RecurringRuleRow rule;
  final String periodKey;
  final RecurringReviewItem? review;

  @override
  State<DueOccurrenceTile> createState() => _DueOccurrenceTileState();
}

class _DueOccurrenceTileState extends State<DueOccurrenceTile> {
  bool _busy = false;
  String? _error;

  Future<void> _act({required bool log}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final timezone = await widget.workspace.core.deviceTimezone();
      if (timezone == null || timezone.isEmpty) throw const FormatException('timezone unavailable');
      final now = DateTime.now().millisecondsSinceEpoch;
      if (log) {
        await widget.workspace.core.logRecurringOccurrence(
          LogRecurringOccurrence(
            operationId: newOperationId(),
            ruleId: widget.rule.id,
            periodKey: widget.periodKey,
            expectedUpdatedAtMs: widget.rule.updatedAtMs,
            nowMs: now,
            timezone: timezone,
          ),
        );
      } else {
        await widget.workspace.core.skipRecurringOccurrence(
          SkipRecurringOccurrence(
            operationId: newOperationId(),
            ruleId: widget.rule.id,
            periodKey: widget.periodKey,
            expectedUpdatedAtMs: widget.rule.updatedAtMs,
            nowMs: now,
            timezone: timezone,
          ),
        );
      }
      await widget.workspace.reload();
      Feel.commit();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.t(EconomieCommon.occurrenceActionFailed);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${widget.rule.title} · ${displayDate(context, widget.periodKey)}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: EconomieTokens.of(context).text1,
                ),
              ),
            ),
            Text(
              moneyText(context, widget.rule.amountMinor, widget.rule.currency),
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ],
        ),
        if (widget.review != null) ...[
          const SizedBox(height: Space.xs),
          Quiet(
            '${context.t(EconomieCommon.reviewNeeded)}: ${recurringReviewReason(context, widget.review!.reason)}',
          ),
        ],
        const SizedBox(height: Space.xs),
        Wrap(
          spacing: Space.sm,
          children: [
            if (widget.review?.reason != 'reconciliation_order_ambiguous')
              FilledButton.tonalIcon(
                key: ValueKey('log-occurrence-${widget.rule.id}'),
                onPressed: _busy ? null : () => _act(log: true),
                icon: const Icon(LucideIcons.check),
                label: Text(context.t(EconomieCommon.logNow)),
              ),
            TextButton(
              key: ValueKey('skip-occurrence-${widget.rule.id}'),
              onPressed: _busy ? null : () => _act(log: false),
              child: Text(context.t(EconomieCommon.skipNow)),
            ),
          ],
        ),
        if (_error case final error?) ...[
          const SizedBox(height: Space.xs),
          Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ],
    ),
  );
}

/// Opens the recurring-rule creation/editing surface.
Future<void> showRecurringSheet(
  BuildContext context,
  Workspace workspace, {
  RecurringRuleRow? rule,
}) => showModalBottomSheet<void>(
  sheetAnimationStyle: motionStyle(context),
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => RecurringSheet(workspace: workspace, rule: rule),
);

class RecurringSheet extends StatefulWidget {
  const RecurringSheet({super.key, required this.workspace, this.rule});

  final Workspace workspace;
  final RecurringRuleRow? rule;

  @override
  State<RecurringSheet> createState() => _RecurringSheetState();
}

class _RecurringSheetState extends State<RecurringSheet> {
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late EntryType _type;
  late Cadence _cadence;
  late DateTime? _nextDue;
  late bool _automation;
  String? _accountId;
  String? _categoryId;
  String? _error;
  bool _busy = false;
  RecurringRuleRow? _rule;

  bool get editing => _rule != null;

  @override
  void initState() {
    super.initState();
    _rule = widget.rule;
    final rule = widget.rule;
    _title = TextEditingController(text: rule?.title ?? '');
    _amount = TextEditingController(text: rule == null ? '' : minorUnitsText(rule.amountMinor));
    _type = rule?.entryType == EntryType.refund
        ? EntryType.refund
        : rule?.entryType == EntryType.income
        ? EntryType.income
        : EntryType.expense;
    _cadence = rule?.cadence ?? Cadence.monthly;
    _nextDue = parseIsoDate(rule?.nextDueOn ?? '') ?? DateTime.now();
    _automation = rule?.automationEnabled ?? true;
    _accountId = rule == null ? widget.workspace.activeAccounts.firstOrNull?.id : rule.accountId;
    _categoryId = rule?.categoryId ?? widget.workspace.manageableActiveCategories.firstOrNull?.id;
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showAccessibleDatePicker(
      context: context,
      initialDate: _nextDue ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null && mounted) setState(() => _nextDue = picked);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final due = _nextDue;
    if (title.isEmpty || due == null) {
      setState(() => _error = context.t(EconomieCommon.recurringSaveFailed));
      return;
    }
    if ((_type == EntryType.expense || _type == EntryType.refund) && _categoryId == null) {
      setState(() => _error = context.t(EconomieCommon.recurringSaveFailed));
      return;
    }
    int amount;
    try {
      amount = await widget.workspace.core.parseAmountMinor(_amount.text.trim(), 2);
    } on Object {
      setState(() => _error = context.t(EconomieCommon.invalidAmount));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final dueText = isoDate(due);
      final category = _type == EntryType.income ? null : _categoryId;
      final anchor = _cadence == Cadence.monthly ? due.day : 0;
      final rule = _rule;
      if (rule == null) {
        await widget.workspace.core.createRecurringRule(
          NewRecurringRule(
            operationId: newOperationId(),
            title: title,
            amountMinor: amount,
            currency: 'CAD',
            entryType: _type,
            categoryId: category,
            accountId: _accountId,
            cadence: _cadence,
            nextDueOn: dueText,
            active: true,
            automationEnabled: _automation,
            anchorDayOfMonth: anchor,
            nowMs: now,
          ),
        );
      } else {
        await widget.workspace.core.editRecurringRule(
          EditRecurringRule(
            operationId: newOperationId(),
            ruleId: rule.id,
            expectedUpdatedAtMs: rule.updatedAtMs,
            title: title,
            amountMinor: amount,
            currency: rule.currency,
            entryType: _type,
            categoryId: category,
            accountId: _accountId,
            cadence: _cadence,
            nextDueOn: dueText,
            anchorDayOfMonth: anchor,
            nowMs: now,
          ),
        );
      }
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.t(EconomieCommon.recurringSaveFailed);
        });
      }
    }
  }

  Future<void> _setAutomation(bool value) async {
    final rule = _rule;
    if (rule == null) {
      setState(() => _automation = value);
      return;
    }
    try {
      await widget.workspace.core.setRecurringAutomation(
        SetRecurringAutomation(
          operationId: newOperationId(),
          ruleId: rule.id,
          automationEnabled: value,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
      if (mounted) {
        setState(() {
          _rule = widget.workspace.recurringRuleById(rule.id) ?? _rule;
          _automation = value;
        });
      }
    } on Object {
      if (mounted) setState(() => _error = context.t(EconomieCommon.recurringSaveFailed));
    }
  }

  Future<void> _setActive(bool value) async {
    final rule = _rule;
    if (rule == null) return;
    try {
      await widget.workspace.core.setRecurringActive(
        SetRecurringActive(
          operationId: newOperationId(),
          ruleId: rule.id,
          active: value,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) setState(() => _error = context.t(EconomieCommon.recurringSaveFailed));
    }
  }

  Future<void> _archive() async {
    final rule = _rule;
    if (rule == null) return;
    final confirmed = await showAdaptiveDialog<bool>(
      animationStyle: motionStyle(context),
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.t(EconomieCommon.archiveRecurring)),
        content: Text(dialogContext.t(EconomieCommon.archiveRecurringBody)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.t(EconomieCommon.cancel)),
          ),
          FilledButton(
            key: const ValueKey('confirm-archive-recurring'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.t(EconomieCommon.archiveRecurring)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.workspace.core.archiveRecurringRule(
        ArchiveRecurringRule(
          operationId: newOperationId(),
          ruleId: rule.id,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) setState(() => _error = context.t(EconomieCommon.recurringSaveFailed));
    }
  }

  Future<void> _restore() async {
    final rule = _rule;
    if (rule == null) return;
    try {
      await widget.workspace.core.restoreRecurringRule(
        RestoreRecurringRule(
          operationId: newOperationId(),
          ruleId: rule.id,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) setState(() => _error = context.t(EconomieCommon.recurringSaveFailed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rule = _rule;
    final accountChoices = [
      ...widget.workspace.activeAccounts,
      if (rule?.accountId != null &&
          widget.workspace.activeAccounts.every((account) => account.id != rule!.accountId))
        ?widget.workspace.accountById(rule!.accountId),
    ];
    final categoryChoices = [
      ...widget.workspace.manageableActiveCategories,
      if (rule?.categoryId != null &&
          widget.workspace.manageableActiveCategories.every(
            (category) => category.id != rule!.categoryId,
          ))
        ?widget.workspace.categoryById(rule!.categoryId),
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: Space.xl,
          right: Space.xl,
          bottom: MediaQuery.viewInsetsOf(context).bottom + Space.xl,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.t(editing ? EconomieCommon.editRecurring : EconomieCommon.addRecurring),
                style: TextStyle(
                  fontSize: TypeScale.title,
                  fontWeight: FontWeight.w700,
                  color: EconomieTokens.of(context).text1,
                ),
              ),
              const SizedBox(height: Space.lg),
              Wrap(
                key: const ValueKey('recurring-type'),
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final type in [EntryType.expense, EntryType.refund, EntryType.income])
                    ChoiceChip(
                      key: ValueKey('recurring-type-${type.name}'),
                      selected: _type == type,
                      onSelected: (_) {
                        Feel.selection();
                        setState(() => _type = type);
                      },
                      label: Text(context.t(entryTypeText(type))),
                    ),
                ],
              ),
              const SizedBox(height: Space.md),
              TextField(
                key: const ValueKey('recurring-title-field'),
                controller: _title,
                decoration: InputDecoration(labelText: context.t(EconomieCommon.title)),
              ),
              const SizedBox(height: Space.md),
              TextField(
                key: const ValueKey('recurring-amount-field'),
                controller: _amount,
                decoration: InputDecoration(
                  labelText: context.t(EconomieCommon.amount),
                  hintText: context.t(EconomieCommon.amountHint),
                ),
              ),
              const SizedBox(height: Space.md),
              DropdownButtonFormField<Cadence>(
                key: const ValueKey('recurring-cadence'),
                initialValue: _cadence,
                decoration: InputDecoration(labelText: context.t(EconomieCommon.cadence)),
                items: [
                  for (final cadence in Cadence.values)
                    DropdownMenuItem(value: cadence, child: Text(context.t(cadenceText(cadence)))),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _cadence = value);
                },
              ),
              const SizedBox(height: Space.md),
              OutlinedButton.icon(
                key: const ValueKey('recurring-date-button'),
                onPressed: _pickDate,
                icon: const Icon(LucideIcons.calendar),
                label: Text(
                  _nextDue == null
                      ? context.t(EconomieCommon.nextDue)
                      : '${context.t(EconomieCommon.nextDue)} ${displayDate(context, isoDate(_nextDue!))}',
                ),
              ),
              const SizedBox(height: Space.md),
              DropdownButtonFormField<String?>(
                key: const ValueKey('recurring-account'),
                initialValue: _accountId,
                decoration: InputDecoration(labelText: context.t(EconomieCommon.accountOptional)),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(context.t(EconomieCommon.noAccountEffect)),
                  ),
                  for (final account in accountChoices)
                    DropdownMenuItem<String?>(value: account.id, child: Text(account.name)),
                ],
                onChanged: (value) => setState(() => _accountId = value),
              ),
              if (_type != EntryType.income) ...[
                const SizedBox(height: Space.md),
                DropdownButtonFormField<String>(
                  key: const ValueKey('recurring-category'),
                  initialValue: _categoryId,
                  decoration: InputDecoration(labelText: context.t(EconomieCommon.bucket)),
                  items: [
                    for (final category in categoryChoices)
                      DropdownMenuItem(
                        value: category.id,
                        child: Text(categoryLabel(context, category)),
                      ),
                  ],
                  onChanged: (value) => setState(() => _categoryId = value),
                ),
              ],
              const SizedBox(height: Space.md),
              SwitchListTile.adaptive(
                key: const ValueKey('recurring-automation-switch'),
                contentPadding: EdgeInsets.zero,
                value: _automation,
                onChanged: _busy ? null : _setAutomation,
                title: Text(context.t(EconomieCommon.automaticSaving)),
                subtitle: Text(context.t(EconomieCommon.automaticSavingHint)),
              ),
              if (_error case final error?) ...[
                const SizedBox(height: Space.md),
                Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: Space.lg),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  if (rule != null && rule.archivedAtMs == null)
                    TextButton(
                      key: const ValueKey('pause-resume-recurring'),
                      onPressed: () => _setActive(!rule.active),
                      child: Text(
                        context.t(rule.active ? EconomieCommon.pause : EconomieCommon.resume),
                      ),
                    ),
                  if (rule != null && rule.archivedAtMs == null)
                    TextButton(
                      key: const ValueKey('archive-recurring'),
                      onPressed: _archive,
                      child: Text(context.t(EconomieCommon.archiveRecurring)),
                    ),
                  if (rule != null && rule.archivedAtMs != null)
                    TextButton(
                      key: const ValueKey('restore-recurring'),
                      onPressed: _restore,
                      child: Text(context.t(EconomieCommon.restoreRecurring)),
                    ),
                ],
              ),
              const SizedBox(height: Space.md),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const ValueKey('save-recurring'),
                  onPressed: _busy || rule?.archivedAtMs != null ? null : _save,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.check),
                  label: Text(context.t(EconomieCommon.saveRecurring)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
