// KindBudget-style quick entry. The sheet collects member intent; exact
// posting, transfer, correction and reversal rules remain in the Rust core.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ledger_common.dart';
import 'operation.dart';
import 'ui.dart';
import 'workspace.dart';

/// Opens the quick-entry sheet for a new entry or one existing correction.
Future<void> showEntrySheet(BuildContext context, Workspace workspace, {TransactionRow? row}) =>
    showModalBottomSheet<void>(
      sheetAnimationStyle: motionStyle(context),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => EntrySheet(workspace: workspace, row: row),
    );

class EntrySheet extends StatefulWidget {
  const EntrySheet({super.key, required this.workspace, this.row});

  final Workspace workspace;
  final TransactionRow? row;

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late final TextEditingController _taxCategory;
  late EntryType _type;
  String? _accountId;
  String? _transferToId;
  String? _categoryId;
  MoodTag? _mood;
  String? _helper;
  bool _advanced = false;
  bool _preTaxIncome = false;
  bool _taxDeductible = false;
  bool _exactTime = false;
  DateTime? _date;
  DateTime? _today;
  TimeOfDay? _time;
  bool _timeTouched = false;
  String? _timezone;
  String? _error;
  bool _saving = false;

  bool get editing => widget.row != null;

  @override
  void initState() {
    super.initState();
    final row = widget.row;
    _title = TextEditingController(text: row?.title ?? '');
    _amount = TextEditingController(text: row == null ? '' : minorUnitsText(row.amountMinor));
    _note = TextEditingController(text: row?.note ?? '');
    _taxCategory = TextEditingController(text: row?.taxCategory ?? '');
    _type = row?.entryType ?? EntryType.expense;
    _accountId = row?.accountId ?? widget.workspace.activeAccounts.firstOrNull?.id;
    _transferToId = row?.transferToAccountId;
    _categoryId = row?.categoryId ?? widget.workspace.activeCategories.firstOrNull?.id;
    final rowMood = row?.moodTag;
    _mood = rowMood == null
        ? null
        : MoodTag.values.where((mood) => mood.name == rowMood).firstOrNull;
    _preTaxIncome = row?.isPreTaxIncome ?? false;
    _taxDeductible = row?.isTaxDeductible ?? false;
    _exactTime = row == null || row.occurredAtMs != null;
    if (row == null) _time = TimeOfDay.now();
    if (row case final row?) {
      _date = parseIsoDate(row.occurredOn);
      if (row.occurredAtMs case final at?) {
        final local = DateTime.fromMillisecondsSinceEpoch(at);
        _time = TimeOfDay(hour: local.hour, minute: local.minute);
      }
    }
    _prepareCalendar();
  }

  Future<void> _prepareCalendar() async {
    final timezone = await widget.workspace.core.deviceTimezone();
    if (!mounted) return;
    if (timezone == null) {
      setState(() => _error = context.t(EconomieCommon.timezoneUnavailable));
      return;
    }
    final todayText = await widget.workspace.core.civilDate(
      DateTime.now().millisecondsSinceEpoch,
      timezone,
    );
    if (!mounted) return;
    setState(() {
      _timezone = timezone;
      _today = parseIsoDate(todayText);
      _date ??= _today;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    _taxCategory.dispose();
    super.dispose();
  }

  bool get _usesBucket => _type == EntryType.expense || _type == EntryType.refund;

  String? get _selectedTransferFallback {
    if (_transferToId != null && _transferToId != _accountId) return _transferToId;
    return widget.workspace.activeAccounts
        .where((account) => account.id != _accountId)
        .firstOrNull
        ?.id;
  }

  Future<void> _pickDate() async {
    final today = _today ?? _date ?? DateTime.now();
    final picked = await showAccessibleDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        if (!editing) {
          final isToday = _today != null && isoDate(picked) == isoDate(_today!);
          _exactTime = isToday;
          _time = isToday ? TimeOfDay.now() : null;
          _timeTouched = false;
        }
      });
    }
  }

  Future<void> _pickTime() async {
    final picked = await showAccessibleTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (picked != null && mounted) {
      setState(() {
        _timeTouched = picked != _time;
        _time = picked;
      });
    }
  }

  Future<bool> _confirmRounding(AmountEvaluation evaluation) async {
    final rounded = evaluation.roundedMinor;
    if (rounded == null) return false;
    final accepted = await showAdaptiveDialog<bool>(
      animationStyle: motionStyle(context),
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(dialogContext.t(EconomieCommon.roundingTitle)),
        content: Text(
          dialogContext.tf(EconomieCommon.roundingBody, {
            'exact': evaluation.exactText,
            'rounded': moneyText(dialogContext, rounded, 'CAD', sensitive: false),
          }),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.t(EconomieCommon.cancel)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.t(EconomieCommon.useRounded)),
          ),
        ],
      ),
    );
    return accepted ?? false;
  }

  Future<int?> _evaluateAmount() async {
    final expression = _amount.text.trim();
    if (expression.isEmpty) return null;
    final evaluation = _helper == null
        ? await widget.workspace.core.evaluateAmountExpression(expression, 2)
        : await widget.workspace.core.evaluateAmountHelper(expression, _helper!, 2);
    if (evaluation.exact) return evaluation.exactMinor;
    if (await _confirmRounding(evaluation)) return evaluation.roundedMinor;
    return null;
  }

  int? _occurredAt(int entryNowMs) {
    if (!_exactTime || _date == null) return null;
    if (!editing && !_timeTouched && _today != null && isoDate(_date!) == isoDate(_today!)) {
      return entryNowMs;
    }
    if (!editing || _timeTouched || widget.row?.occurredAtMs == null) {
      final time = _time;
      if (time == null) return null;
      return DateTime(
        _date!.year,
        _date!.month,
        _date!.day,
        time.hour,
        time.minute,
      ).millisecondsSinceEpoch;
    }
    final original = DateTime.fromMillisecondsSinceEpoch(widget.row!.occurredAtMs!);
    return DateTime(
      _date!.year,
      _date!.month,
      _date!.day,
      original.hour,
      original.minute,
      original.second,
      original.millisecond,
    ).millisecondsSinceEpoch;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final timezone = _timezone;
      final date = _date;
      final title = _title.text.trim();
      final note = _note.text.trim();
      final tax = _taxCategory.text.trim();
      if (timezone == null || date == null || title.isEmpty || (_exactTime && _time == null)) {
        throw const FormatException('missing required member input');
      }
      if (_accountId == null ||
          (_usesBucket && _categoryId == null) ||
          (_type == EntryType.transfer && _selectedTransferFallback == null)) {
        throw const FormatException('missing ledger target');
      }
      final int? amount;
      try {
        amount = await _evaluateAmount();
      } catch (_) {
        throw const FormatException('bad amount expression');
      }
      if (amount == null || amount <= 0) throw const FormatException('bad amount');
      final now = DateTime.now().millisecondsSinceEpoch;
      if (widget.row case final row?) {
        await widget.workspace.core.editTransaction(
          EditTransaction(
            operationId: newOperationId(),
            transactionId: row.id,
            title: title,
            amountMinor: amount,
            categoryId: _usesBucket ? _categoryId : null,
            moodTag: _type == EntryType.expense ? _mood : null,
            note: note.isEmpty ? null : note,
            occurredOn: isoDate(date),
            occurredAtMs: _occurredAt(now),
            isPreTaxIncome: _type == EntryType.income && _preTaxIncome,
            isTaxDeductible: _type == EntryType.expense && _taxDeductible,
            taxCategory: _type == EntryType.expense && _taxDeductible && tax.isNotEmpty
                ? tax
                : null,
            nowMs: now,
            timezone: timezone,
          ),
        );
      } else {
        await widget.workspace.core.createTransaction(
          NewTransaction(
            operationId: newOperationId(),
            title: title,
            amountMinor: amount,
            currency: 'CAD',
            entryType: _type,
            accountId: _accountId,
            categoryId: _usesBucket ? _categoryId : null,
            moodTag: _type == EntryType.expense ? _mood : null,
            note: note.isEmpty ? null : note,
            occurredOn: isoDate(date),
            occurredAtMs: _occurredAt(now),
            transferToAccountId: _type == EntryType.transfer ? _selectedTransferFallback : null,
            transferToAmountMinor: _type == EntryType.transfer ? amount : null,
            reconciliationAccountId: null,
            isPreTaxIncome: _type == EntryType.income && _preTaxIncome,
            isTaxDeductible: _type == EntryType.expense && _taxDeductible,
            taxCategory: _type == EntryType.expense && _taxDeductible && tax.isNotEmpty
                ? tax
                : null,
            nowMs: now,
            timezone: timezone,
          ),
        );
      }
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on FormatException {
      if (mounted) {
        setState(() {
          _error = context.t(EconomieCommon.invalidEntry);
          _saving = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = context.t(
            error is Failure && error.code == 'reconciliation_order_ambiguous'
                ? EconomieCommon.sameDayNeedsExactTime
                : EconomieCommon.entrySaveFailed,
          );
          _saving = false;
        });
      }
    }
  }

  Future<void> _delete() async {
    final row = widget.row;
    if (row == null) return;
    final confirmed = await showAdaptiveDialog<bool>(
      animationStyle: motionStyle(context),
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(dialogContext.t(EconomieCommon.deleteEntryTitle)),
        content: Text(dialogContext.t(EconomieCommon.deleteEntryBody)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.t(EconomieCommon.cancel)),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-entry'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.t(EconomieCommon.delete)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.workspace.core.deleteTransaction(
        DeleteTransaction(
          operationId: newOperationId(),
          transactionId: row.id,
          nowMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await widget.workspace.reload();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _error = context.t(EconomieCommon.entrySaveFailed));
    }
  }

  Widget _field(String label, TextEditingController controller, {String? hint, int maxLines = 1}) =>
      TextField(
        controller: controller,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final accounts = [...widget.workspace.activeAccounts];
    for (final linkedId in [widget.row?.accountId, widget.row?.transferToAccountId]) {
      final linked = widget.workspace.accountById(linkedId);
      if (linked != null && accounts.every((account) => account.id != linked.id)) {
        accounts.add(linked);
      }
    }
    final categories = [...widget.workspace.activeCategories];
    final originalCategory = widget.workspace.categoryById(widget.row?.categoryId);
    if (originalCategory != null &&
        categories.every((category) => category.id != originalCategory.id)) {
      categories.add(originalCategory);
    }
    final transferChoices = [
      for (final account in accounts)
        if (account.id != _accountId) account,
    ];
    final effectiveTransferTarget =
        transferChoices.any((account) => account.id == _selectedTransferFallback)
        ? _selectedTransferFallback
        : null;
    return Padding(
      padding: EdgeInsets.only(left: Space.lg, right: Space.lg, bottom: bottom + Space.lg),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(editing ? EconomieCommon.editEntry : EconomieCommon.quickEntry),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: Space.md),
            if (!editing) ...[
              Wrap(
                key: const ValueKey('entry-type'),
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final type in EntryType.values)
                    ChoiceChip(
                      key: ValueKey('entry-type-${type.name}'),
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
            ] else ...[
              Quiet(context.t(EconomieCommon.entryCorrectionNote)),
              const SizedBox(height: Space.md),
            ],
            _field(
              context.t(EconomieCommon.title),
              _title,
              hint: context.t(EconomieCommon.entryTitleHint),
            ),
            const SizedBox(height: Space.md),
            _field(
              context.t(EconomieCommon.amount),
              _amount,
              hint: context.t(EconomieCommon.amountExpressionHint),
            ),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final helper in ['split2', 'plus10', 'tip15', 'plus20'])
                  ChoiceChip(
                    key: ValueKey('helper-$helper'),
                    selected: _helper == helper,
                    onSelected: (selected) => setState(() => _helper = selected ? helper : null),
                    label: Text(
                      context.t(switch (helper) {
                        'split2' => EconomieCommon.splitHalf,
                        'plus10' => EconomieCommon.plusTen,
                        'tip15' => EconomieCommon.tip15,
                        _ => EconomieCommon.plusTwenty,
                      }),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String>(
              key: const ValueKey('entry-account'),
              initialValue: accounts.any((account) => account.id == _accountId) ? _accountId : null,
              decoration: InputDecoration(
                labelText: context.t(EconomieCommon.account),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final account in accounts)
                  DropdownMenuItem(value: account.id, child: Text(account.name)),
              ],
              onChanged: editing ? null : (value) => setState(() => _accountId = value),
            ),
            if (_type == EntryType.transfer) ...[
              const SizedBox(height: Space.md),
              DropdownButtonFormField<String>(
                key: const ValueKey('entry-transfer-target'),
                initialValue: effectiveTransferTarget,
                decoration: InputDecoration(
                  labelText: context.t(EconomieCommon.transferTo),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final account in transferChoices)
                    DropdownMenuItem(value: account.id, child: Text(account.name)),
                ],
                onChanged: editing ? null : (value) => setState(() => _transferToId = value),
              ),
            ],
            if (_usesBucket) ...[
              const SizedBox(height: Space.md),
              if (categories.isEmpty)
                Quiet(context.t(EconomieCommon.noBucketsYet))
              else
                DropdownButtonFormField<String>(
                  key: const ValueKey('entry-bucket'),
                  initialValue: categories.any((category) => category.id == _categoryId)
                      ? _categoryId
                      : null,
                  decoration: InputDecoration(
                    labelText: context.t(EconomieCommon.bucket),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final category in categories)
                      DropdownMenuItem(
                        value: category.id,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(categoryIcon(category.iconKey), size: 18),
                            const SizedBox(width: Space.sm),
                            Text(categoryLabel(context, category)),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _categoryId = value),
                ),
            ],
            if (_type == EntryType.expense) ...[
              const SizedBox(height: Space.md),
              Text(context.t(EconomieCommon.mood), style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final mood in MoodTag.values)
                    ChoiceChip(
                      key: ValueKey('mood-${mood.name}'),
                      selected: _mood == mood,
                      onSelected: (selected) => setState(() => _mood = selected ? mood : null),
                      label: Text(context.t(moodText(mood))),
                    ),
                ],
              ),
            ],
            TextButton.icon(
              key: const ValueKey('entry-advanced-toggle'),
              onPressed: () => setState(() => _advanced = !_advanced),
              icon: Icon(_advanced ? LucideIcons.chevronUp : LucideIcons.chevronDown),
              label: Text(
                context.t(_advanced ? EconomieCommon.hideDetails : EconomieCommon.moreDetails),
              ),
            ),
            if (_advanced) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.t(EconomieCommon.date)),
                subtitle: Text(_date == null ? '—' : displayDate(context, isoDate(_date!))),
                trailing: const Icon(LucideIcons.calendar),
                onTap: _pickDate,
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(context.t(EconomieCommon.exactTime)),
                value: _exactTime,
                onChanged: (value) => setState(() => _exactTime = value),
              ),
              if (_exactTime)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _time == null ? '—' : MaterialLocalizations.of(context).formatTimeOfDay(_time!),
                  ),
                  trailing: const Icon(LucideIcons.clock),
                  onTap: _pickTime,
                ),
              const SizedBox(height: Space.sm),
              _field(context.t(EconomieCommon.note), _note, maxLines: 2),
              if (_type == EntryType.income)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.t(EconomieCommon.preTaxIncome)),
                  value: _preTaxIncome,
                  onChanged: (value) => setState(() => _preTaxIncome = value ?? false),
                ),
              if (_type == EntryType.expense) ...[
                CheckboxListTile(
                  key: const ValueKey('entry-tax-deductible'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.t(EconomieCommon.taxDeductible)),
                  value: _taxDeductible,
                  onChanged: (value) => setState(() => _taxDeductible = value ?? false),
                ),
                if (_taxDeductible) _field(context.t(EconomieCommon.taxCategory), _taxCategory),
              ],
            ],
            if (_error case final error?) ...[
              const SizedBox(height: Space.sm),
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: Space.lg),
            Row(
              children: [
                if (editing)
                  TextButton.icon(
                    key: const ValueKey('delete-entry'),
                    onPressed: _delete,
                    icon: const Icon(LucideIcons.trash2),
                    label: Text(context.t(EconomieCommon.delete)),
                  ),
                const Spacer(),
                FilledButton.icon(
                  key: const ValueKey('save-entry'),
                  onPressed: _saving ? null : _save,
                  icon: const Icon(LucideIcons.check),
                  label: Text(context.t(EconomieCommon.saveEntry)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
