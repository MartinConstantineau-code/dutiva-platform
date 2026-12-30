// Activity history filter controls. The sheet collects member intent; the core
// remains the only implementation of matching.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:material_ui/material_ui.dart';

import 'ledger_common.dart';
import 'ui.dart';
import 'workspace.dart';

class ActivityHistoryFilter {
  const ActivityHistoryFilter({
    this.entryType,
    this.accountId,
    this.categoryId,
    this.moodTag,
    this.taxReview,
    this.startOn,
    this.endOn,
  });

  final EntryType? entryType;
  final String? accountId;
  final String? categoryId;
  final String? moodTag;
  final TaxReviewFilter? taxReview;
  final String? startOn;
  final String? endOn;

  int get activeCount => [
    entryType,
    accountId,
    categoryId,
    moodTag,
    taxReview,
    startOn,
    endOn,
  ].where((value) => value != null).length;
}

bool _validIsoDate(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) return false;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return false;
  final parsed = DateTime(year, month, day);
  return parsed.year == year && parsed.month == month && parsed.day == day;
}

Future<ActivityHistoryFilter?> showActivityFilterSheet(
  BuildContext context,
  Workspace workspace,
  ActivityHistoryFilter current,
) => showModalBottomSheet<ActivityHistoryFilter>(
  sheetAnimationStyle: motionStyle(context),
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (sheetContext) => _ActivityFilterSheet(workspace: workspace, current: current),
);

class _ActivityFilterSheet extends StatefulWidget {
  const _ActivityFilterSheet({required this.workspace, required this.current});

  final Workspace workspace;
  final ActivityHistoryFilter current;

  @override
  State<_ActivityFilterSheet> createState() => _ActivityFilterSheetState();
}

class _ActivityFilterSheetState extends State<_ActivityFilterSheet> {
  late EntryType? _entryType = widget.current.entryType;
  late String? _accountId = widget.current.accountId;
  late String? _categoryId = widget.current.categoryId;
  late String? _moodTag = widget.current.moodTag;
  late TaxReviewFilter? _taxReview = widget.current.taxReview;
  late final TextEditingController _start = TextEditingController(
    text: widget.current.startOn ?? '',
  );
  late final TextEditingController _end = TextEditingController(text: widget.current.endOn ?? '');
  bool _invalidDates = false;

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  void _clear() => setState(() {
    _entryType = null;
    _accountId = null;
    _categoryId = null;
    _moodTag = null;
    _taxReview = null;
    _start.clear();
    _end.clear();
    _invalidDates = false;
  });

  void _done() {
    final start = _start.text.trim();
    final end = _end.text.trim();
    final valid =
        (start.isEmpty || _validIsoDate(start)) &&
        (end.isEmpty || _validIsoDate(end)) &&
        (start.isEmpty || end.isEmpty || start.compareTo(end) <= 0);
    if (!valid) {
      setState(() => _invalidDates = true);
      return;
    }
    Navigator.pop(
      context,
      ActivityHistoryFilter(
        entryType: _entryType,
        accountId: _accountId,
        categoryId: _categoryId,
        moodTag: _moodTag,
        taxReview: _taxReview,
        startOn: start.isEmpty ? null : start,
        endOn: end.isEmpty ? null : end,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.workspace.accounts;
    final categories = widget.workspace.categories;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.lg,
        0,
        Space.lg,
        Space.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.t(EconomieCommon.filterHistory),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: Space.lg),
            DropdownButtonFormField<EntryType?>(
              isExpanded: true,
              key: const ValueKey('filter-entry-type'),
              initialValue: _entryType,
              decoration: InputDecoration(labelText: context.t(EconomieCommon.entryType)),
              items: [
                DropdownMenuItem(value: null, child: Text(context.t(EconomieCommon.allTypes))),
                for (final type in EntryType.values)
                  DropdownMenuItem(value: type, child: Text(context.t(entryTypeText(type)))),
              ],
              onChanged: (value) => setState(() => _entryType = value),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              key: const ValueKey('filter-account'),
              initialValue: _accountId,
              decoration: InputDecoration(labelText: context.t(EconomieCommon.account)),
              items: [
                DropdownMenuItem(value: null, child: Text(context.t(EconomieCommon.allAccounts))),
                for (final account in accounts)
                  DropdownMenuItem(value: account.id, child: Text(account.name)),
              ],
              onChanged: (value) => setState(() => _accountId = value),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              key: const ValueKey('filter-category'),
              initialValue: _categoryId,
              decoration: InputDecoration(labelText: context.t(EconomieCommon.bucket)),
              items: [
                DropdownMenuItem(value: null, child: Text(context.t(EconomieCommon.allBuckets))),
                for (final category in categories)
                  DropdownMenuItem(
                    value: category.id,
                    child: Text(categoryLabel(context, category)),
                  ),
              ],
              onChanged: (value) => setState(() => _categoryId = value),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              key: const ValueKey('filter-mood'),
              initialValue: _moodTag,
              decoration: InputDecoration(labelText: context.t(EconomieCommon.mood)),
              items: [
                DropdownMenuItem(value: null, child: Text(context.t(EconomieCommon.anyMood))),
                for (final mood in MoodTag.values)
                  DropdownMenuItem(value: mood.name, child: Text(context.t(moodText(mood)))),
              ],
              onChanged: (value) => setState(() => _moodTag = value),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<TaxReviewFilter?>(
              isExpanded: true,
              key: const ValueKey('filter-tax'),
              initialValue: _taxReview,
              decoration: InputDecoration(labelText: context.t(EconomieCommon.taxDeductible)),
              items: [
                DropdownMenuItem(value: null, child: Text(context.t(EconomieCommon.taxAny))),
                DropdownMenuItem(
                  value: TaxReviewFilter.flagged,
                  child: Text(context.t(EconomieCommon.taxFlaggedOnly)),
                ),
                DropdownMenuItem(
                  value: TaxReviewFilter.unflagged,
                  child: Text(context.t(EconomieCommon.taxUnflaggedOnly)),
                ),
              ],
              onChanged: (value) => setState(() => _taxReview = value),
            ),
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('filter-start-date'),
                    controller: _start,
                    decoration: InputDecoration(
                      labelText: context.t(EconomieCommon.startDate),
                      hintText: 'YYYY-MM-DD',
                    ),
                    keyboardType: TextInputType.datetime,
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: TextField(
                    key: const ValueKey('filter-end-date'),
                    controller: _end,
                    decoration: InputDecoration(
                      labelText: context.t(EconomieCommon.endDate),
                      hintText: 'YYYY-MM-DD',
                    ),
                    keyboardType: TextInputType.datetime,
                  ),
                ),
              ],
            ),
            if (_invalidDates) ...[
              const SizedBox(height: Space.sm),
              Quiet(context.t(EconomieCommon.invalidDateRange)),
            ],
            const SizedBox(height: Space.lg),
            Row(
              children: [
                TextButton(
                  key: const ValueKey('clear-history-filters'),
                  onPressed: _clear,
                  child: Text(context.t(EconomieCommon.clearFilters)),
                ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('apply-history-filters'),
                  onPressed: _done,
                  child: Text(context.t(EconomieCommon.done)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
