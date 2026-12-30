// Effective-dated budget-limit surfaces. The sheets collect intent only;
// exact allocation history and transfer legality stay in the Rust core.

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

/// Opens the effective-dated monthly limit sheet for one bucket.
Future<void> showBudgetLimitSheet(BuildContext context, Workspace workspace, Category category) =>
    showModalBottomSheet<void>(
      sheetAnimationStyle: motionStyle(context),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BudgetLimitSheet(workspace: workspace, category: category),
    );

class BudgetLimitSheet extends StatefulWidget {
  const BudgetLimitSheet({super.key, required this.workspace, required this.category});

  final Workspace workspace;
  final Category category;

  @override
  State<BudgetLimitSheet> createState() => _BudgetLimitSheetState();
}

class _BudgetLimitSheetState extends State<BudgetLimitSheet> {
  late final TextEditingController _month;
  late final TextEditingController _amount;
  late bool _limited;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final row = widget.workspace.budgetByCategoryId(widget.category.id);
    _month = TextEditingController(text: widget.workspace.currentMonth ?? '');
    _amount = TextEditingController(
      text: row?.allocationMinor == null ? '' : minorUnitsText(row!.allocationMinor!),
    );
    _limited = row?.allocationMinor != null || row == null || !row.allocationPresent;
  }

  @override
  void dispose() {
    _month.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final month = _month.text.trim();
    if (!validMonth(month)) {
      setState(() => _error = context.t(EconomieCommon.invalidMonth));
      return;
    }
    int? limit;
    if (_limited) {
      try {
        limit = await widget.workspace.core.parseNonnegativeAmountMinor(_amount.text.trim(), 2);
      } on Object {
        setState(() => _error = context.t(EconomieCommon.invalidAmount));
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.core.setBudgetAllocation(
        SetBudgetAllocation(
          operationId: newOperationId(),
          categoryId: widget.category.id,
          effectiveMonth: month,
          limitMinor: limit,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.t(EconomieCommon.budgetSaveFailed);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.workspace.budgetByCategoryId(widget.category.id);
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
                context.t(EconomieCommon.editMonthlyLimit),
                style: TextStyle(
                  fontSize: TypeScale.title,
                  fontWeight: FontWeight.w700,
                  color: EconomieTokens.of(context).text1,
                ),
              ),
              const SizedBox(height: Space.sm),
              Text(categoryLabel(context, widget.category)),
              const SizedBox(height: Space.sm),
              Quiet(budgetStatus(context, row, widget.category.currency)),
              const SizedBox(height: Space.lg),
              TextField(
                key: const ValueKey('budget-month-field'),
                controller: _month,
                decoration: InputDecoration(
                  labelText: context.t(EconomieCommon.effectiveMonth),
                  hintText: context.t(EconomieCommon.monthHint),
                ),
              ),
              const SizedBox(height: Space.md),
              ChoiceChip(
                key: const ValueKey('budget-limited-choice'),
                selected: _limited,
                onSelected: (_) {
                  Feel.selection();
                  setState(() => _limited = true);
                },
                label: Text(context.t(EconomieCommon.exactMonthlyLimit)),
              ),
              const SizedBox(height: Space.sm),
              ChoiceChip(
                key: const ValueKey('budget-unlimited-choice'),
                selected: !_limited,
                onSelected: (_) {
                  Feel.selection();
                  setState(() => _limited = false);
                },
                label: Text(context.t(EconomieCommon.unlimitedThisMonth)),
              ),
              if (_limited) ...[
                const SizedBox(height: Space.md),
                TextField(
                  key: const ValueKey('budget-limit-field'),
                  controller: _amount,
                  decoration: InputDecoration(
                    labelText: context.t(EconomieCommon.exactMonthlyLimit),
                    hintText: context.t(EconomieCommon.amountHint),
                  ),
                ),
              ],
              const SizedBox(height: Space.md),
              Quiet(context.t(EconomieCommon.limitAppliesForward)),
              if (_error case final error?) ...[
                const SizedBox(height: Space.md),
                Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: Space.lg),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const ValueKey('save-budget-limit'),
                  onPressed: _busy ? null : _save,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.check),
                  label: Text(context.t(EconomieCommon.saveMonthlyLimit)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the exact budget-room transfer sheet.
Future<void> showBudgetTransferSheet(BuildContext context, Workspace workspace) =>
    showModalBottomSheet<void>(
      sheetAnimationStyle: motionStyle(context),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BudgetTransferSheet(workspace: workspace),
    );

class BudgetTransferSheet extends StatefulWidget {
  const BudgetTransferSheet({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<BudgetTransferSheet> createState() => _BudgetTransferSheetState();
}

class _BudgetTransferSheetState extends State<BudgetTransferSheet> {
  late final TextEditingController _month;
  final TextEditingController _amount = TextEditingController();
  String? _sourceId;
  String? _targetId;
  String? _error;
  bool _busy = false;

  List<Category> get _choices => widget.workspace.manageableActiveCategories;

  @override
  void initState() {
    super.initState();
    _month = TextEditingController(text: widget.workspace.currentMonth ?? '');
    if (_choices.isNotEmpty) _sourceId = _choices.first.id;
    if (_choices.length > 1) _targetId = _choices[1].id;
  }

  @override
  void dispose() {
    _month.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final month = _month.text.trim();
    final source = _sourceId;
    final target = _targetId;
    if (!validMonth(month)) {
      setState(() => _error = context.t(EconomieCommon.invalidMonth));
      return;
    }
    if (source == null || target == null || source == target) {
      setState(() => _error = context.t(EconomieCommon.moveRoomFailed));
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
      await widget.workspace.core.transferBudgetLimit(
        TransferBudgetLimit(
          operationId: newOperationId(),
          sourceCategoryId: source,
          targetCategoryId: target,
          effectiveMonth: month,
          amountMinor: amount,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.t(EconomieCommon.moveRoomFailed);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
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
              context.t(EconomieCommon.moveBudgetRoomTitle),
              style: TextStyle(
                fontSize: TypeScale.title,
                fontWeight: FontWeight.w700,
                color: EconomieTokens.of(context).text1,
              ),
            ),
            const SizedBox(height: Space.sm),
            Quiet(context.t(EconomieCommon.moveBudgetRoomBody)),
            const SizedBox(height: Space.lg),
            DropdownButtonFormField<String>(
              key: const ValueKey('budget-transfer-source'),
              initialValue: _sourceId,
              decoration: InputDecoration(labelText: context.t(EconomieCommon.fromBucket)),
              items: [
                for (final category in _choices)
                  DropdownMenuItem(
                    value: category.id,
                    child: Text(categoryLabel(context, category)),
                  ),
              ],
              onChanged: (value) => setState(() => _sourceId = value),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String>(
              key: const ValueKey('budget-transfer-target'),
              initialValue: _targetId,
              decoration: InputDecoration(labelText: context.t(EconomieCommon.toBucket)),
              items: [
                for (final category in _choices)
                  DropdownMenuItem(
                    value: category.id,
                    child: Text(categoryLabel(context, category)),
                  ),
              ],
              onChanged: (value) => setState(() => _targetId = value),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('budget-transfer-amount'),
              controller: _amount,
              decoration: InputDecoration(
                labelText: context.t(EconomieCommon.roomAmount),
                hintText: context.t(EconomieCommon.amountHint),
              ),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('budget-transfer-month'),
              controller: _month,
              decoration: InputDecoration(
                labelText: context.t(EconomieCommon.effectiveMonth),
                hintText: context.t(EconomieCommon.monthHint),
              ),
            ),
            if (_error case final error?) ...[
              const SizedBox(height: Space.md),
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: Space.lg),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('save-budget-transfer'),
                onPressed: _busy ? null : _save,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.arrowRightLeft),
                label: Text(context.t(EconomieCommon.moveRoom)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
