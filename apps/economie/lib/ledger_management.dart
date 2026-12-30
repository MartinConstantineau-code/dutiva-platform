// Contextual account and bucket management. The sheets collect member intent;
// exact archive, restore and metadata rules remain in the Rust core.

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ledger_common.dart';
import 'operation.dart';
import 'reconciliation.dart';
import 'ui.dart';
import 'workspace.dart';

/// Opens the account creation/editing surface.
Future<void> showAccountSheet(BuildContext context, Workspace workspace, {Account? account}) =>
    showModalBottomSheet<void>(
      sheetAnimationStyle: motionStyle(context),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AccountSheet(workspace: workspace, account: account),
    );

class AccountSheet extends StatefulWidget {
  const AccountSheet({super.key, required this.workspace, this.account});

  final Workspace workspace;
  final Account? account;

  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet> {
  late final TextEditingController _name;
  late final TextEditingController _opening;
  late final TextEditingController _limit;
  late AccountType _type;
  String? _error;
  bool _saving = false;

  bool get editing => widget.account != null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.account?.name ?? '');
    _opening = TextEditingController(
      text: widget.account == null ? '' : minorUnitsText(widget.account!.balanceMinor),
    );
    _limit = TextEditingController(
      text: widget.account == null || widget.account!.creditLimitMinor == 0
          ? ''
          : minorUnitsText(widget.account!.creditLimitMinor),
    );
    _type = widget.account?.accountType ?? AccountType.chequing;
  }

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final name = _name.text.trim();
      if (name.isEmpty) throw const FormatException('blank name');
      final limitText = _limit.text.trim();
      final limit = limitText.isEmpty
          ? 0
          : await widget.workspace.core.parseNonnegativeAmountMinor(limitText, 2);
      if (editing) {
        await widget.workspace.core.editAccount(
          EditAccount(
            operationId: newOperationId(),
            accountId: widget.account!.id,
            name: name,
            creditLimitMinor: limit,
            nowMs: now,
          ),
        );
      } else {
        final timezone = await widget.workspace.core.deviceTimezone();
        if (timezone == null) throw const FormatException('timezone unavailable');
        final openingText = _opening.text.trim();
        if (openingText.isEmpty) throw const FormatException('blank opening');
        final opening = await widget.workspace.core.parseSignedAmountMinor(openingText, 2);
        await widget.workspace.core.createAccount(
          NewAccount(
            operationId: newOperationId(),
            name: name,
            accountType: _type,
            currency: 'CAD',
            openingBalanceMinor: opening,
            creditLimitMinor: limit,
            nowMs: now,
            timezone: timezone,
          ),
        );
      }
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = context.t(EconomieCommon.accountSaveFailed);
          _saving = false;
        });
      }
    }
  }

  Future<void> _archiveOrRestore() async {
    final account = widget.account;
    if (account == null) return;
    final archive = account.archivedAtMs == null;
    if (archive) {
      final confirmed = await showAdaptiveDialog<bool>(
        animationStyle: motionStyle(context),
        context: context,
        builder: (dialogContext) => AlertDialog.adaptive(
          title: Text(dialogContext.t(EconomieCommon.archiveAccount)),
          content: Text(dialogContext.t(EconomieCommon.archiveAccountBody)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(dialogContext.t(EconomieCommon.cancel)),
            ),
            FilledButton(
              key: const ValueKey('confirm-archive-account'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(dialogContext.t(EconomieCommon.archiveAccount)),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (archive) {
        await widget.workspace.core.archiveAccount(
          ArchiveAccount(operationId: newOperationId(), accountId: account.id, nowMs: now),
        );
      } else {
        await widget.workspace.core.restoreAccount(
          RestoreAccount(operationId: newOperationId(), accountId: account.id, nowMs: now),
        );
      }
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = context.t(EconomieCommon.accountSaveFailed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(left: Space.lg, right: Space.lg, bottom: bottom + Space.lg),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(editing ? EconomieCommon.editAccount : EconomieCommon.addAccount),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (editing && widget.account!.archivedAtMs != null) ...[
              const SizedBox(height: Space.sm),
              Quiet(context.t(EconomieCommon.archived)),
            ],
            const SizedBox(height: Space.md),
            if (!editing) ...[
              DropdownButtonFormField<AccountType>(
                key: const ValueKey('new-account-type'),
                initialValue: _type,
                decoration: InputDecoration(
                  labelText: context.t(EconomieCommon.accountType),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final type in AccountType.values)
                    DropdownMenuItem(value: type, child: Text(context.t(accountTypeText(type)))),
                ],
                onChanged: (value) => setState(() => _type = value ?? AccountType.chequing),
              ),
              const SizedBox(height: Space.md),
            ],
            TextField(
              key: const ValueKey('account-name-field'),
              controller: _name,
              decoration: InputDecoration(
                labelText: context.t(EconomieCommon.accountName),
                hintText: context.t(EconomieCommon.accountNameHint),
                border: const OutlineInputBorder(),
              ),
            ),
            if (!editing) ...[
              const SizedBox(height: Space.md),
              if (_type == AccountType.creditCard) ...[
                Quiet(context.t(EconomieCommon.creditCardBalanceHint)),
                const SizedBox(height: Space.sm),
              ],
              TextField(
                key: const ValueKey('account-opening-field'),
                controller: _opening,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: InputDecoration(
                  labelText: context.t(EconomieCommon.openingBalance),
                  hintText: context.t(EconomieCommon.amountHint),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (_type == AccountType.creditCard) ...[
              const SizedBox(height: Space.md),
              TextField(
                controller: _limit,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: context.t(EconomieCommon.creditLimit),
                  hintText: context.t(EconomieCommon.amountHint),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (editing) ...[
              const SizedBox(height: Space.md),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('check-account'),
                    onPressed: widget.account!.archivedAtMs == null
                        ? () => showReconcileSheet(context, widget.workspace, widget.account!)
                        : null,
                    icon: const Icon(LucideIcons.scale),
                    label: Text(context.t(EconomieCommon.checkAccount)),
                  ),
                  TextButton.icon(
                    key: const ValueKey('account-check-history'),
                    onPressed: () =>
                        showReconciliationHistorySheet(context, widget.workspace, widget.account!),
                    icon: const Icon(LucideIcons.history),
                    label: Text(context.t(EconomieCommon.checkHistory)),
                  ),
                ],
              ),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: Space.sm),
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: Space.lg),
            Row(
              children: [
                if (editing)
                  TextButton(
                    key: const ValueKey('archive-account'),
                    onPressed: _archiveOrRestore,
                    child: Text(
                      context.t(
                        widget.account!.archivedAtMs == null
                            ? EconomieCommon.archiveAccount
                            : EconomieCommon.restoreAccount,
                      ),
                    ),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('save-account'),
                  onPressed: _saving ? null : _save,
                  child: Text(context.t(EconomieCommon.save)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the bucket creation/editing surface.
Future<void> showBucketSheet(BuildContext context, Workspace workspace, {Category? category}) =>
    showModalBottomSheet<void>(
      sheetAnimationStyle: motionStyle(context),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BucketSheet(workspace: workspace, category: category),
    );

class BucketSheet extends StatefulWidget {
  const BucketSheet({super.key, required this.workspace, this.category});

  final Workspace workspace;
  final Category? category;

  @override
  State<BucketSheet> createState() => _BucketSheetState();
}

class _BucketSheetState extends State<BucketSheet> {
  static const icons = ['category', 'home', 'groceries', 'sparkles', 'heart', 'umbrella'];
  static const colors = ['sage', 'honey', 'lavender', 'terracotta'];

  late final TextEditingController _name;
  late String _icon;
  late String _color;
  String? _error;
  bool _saving = false;

  bool get editing => widget.category != null;

  Msg iconText(String key) => switch (key) {
    'home' => EconomieCommon.iconHome,
    'groceries' => EconomieCommon.iconGroceries,
    'sparkles' => EconomieCommon.iconSparkles,
    'heart' => EconomieCommon.iconHeart,
    'umbrella' => EconomieCommon.iconUmbrella,
    _ => EconomieCommon.iconCategory,
  };

  Msg colorText(String key) => switch (key) {
    'honey' => EconomieCommon.colorHoney,
    'lavender' => EconomieCommon.colorLavender,
    'terracotta' => EconomieCommon.colorTerracotta,
    _ => EconomieCommon.colorSage,
  };

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.category?.name ?? '');
    _icon = icons.contains(widget.category?.iconKey) ? widget.category!.iconKey : 'category';
    _color = colors.contains(widget.category?.colorKey) ? widget.category!.colorKey : 'sage';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final name = _name.text.trim();
      if (name.isEmpty) throw const FormatException('blank bucket name');
      final now = DateTime.now().millisecondsSinceEpoch;
      if (editing) {
        await widget.workspace.core.editCategory(
          EditCategory(
            operationId: newOperationId(),
            categoryId: widget.category!.id,
            name: name,
            iconKey: _icon,
            colorKey: _color,
            nowMs: now,
          ),
        );
      } else {
        await widget.workspace.core.createCategory(
          NewCategory(
            operationId: newOperationId(),
            name: name,
            iconKey: _icon,
            colorKey: _color,
            currency: 'CAD',
            nowMs: now,
          ),
        );
      }
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = context.t(EconomieCommon.bucketSaveFailed);
          _saving = false;
        });
      }
    }
  }

  Future<void> _archiveOrRestore() async {
    final category = widget.category;
    if (category == null) return;
    final archive = category.archivedAtMs == null;
    if (archive) {
      final confirmed = await showAdaptiveDialog<bool>(
        animationStyle: motionStyle(context),
        context: context,
        builder: (dialogContext) => AlertDialog.adaptive(
          title: Text(dialogContext.t(EconomieCommon.archiveBucket)),
          content: Text(dialogContext.t(EconomieCommon.archiveBucketBody)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(dialogContext.t(EconomieCommon.cancel)),
            ),
            FilledButton(
              key: const ValueKey('confirm-archive-bucket'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(dialogContext.t(EconomieCommon.archiveBucket)),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (archive) {
        await widget.workspace.core.archiveCategory(
          ArchiveCategory(operationId: newOperationId(), categoryId: category.id, nowMs: now),
        );
      } else {
        await widget.workspace.core.restoreCategory(
          RestoreCategory(operationId: newOperationId(), categoryId: category.id, nowMs: now),
        );
      }
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = context.t(EconomieCommon.bucketSaveFailed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(left: Space.lg, right: Space.lg, bottom: bottom + Space.lg),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(editing ? EconomieCommon.editBucket : EconomieCommon.addBucket),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (editing && widget.category!.archivedAtMs != null) ...[
              const SizedBox(height: Space.sm),
              Quiet(context.t(EconomieCommon.archived)),
            ],
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('bucket-name-field'),
              controller: _name,
              decoration: InputDecoration(
                labelText: context.t(EconomieCommon.bucketName),
                hintText: context.t(EconomieCommon.bucketNameHint),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String>(
              key: const ValueKey('bucket-icon-field'),
              initialValue: _icon,
              decoration: InputDecoration(
                labelText: context.t(EconomieCommon.bucketIcon),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final icon in icons)
                  DropdownMenuItem(
                    value: icon,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(categoryIcon(icon), size: 18),
                        const SizedBox(width: Space.sm),
                        Text(context.t(iconText(icon))),
                      ],
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _icon = value ?? 'category'),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<String>(
              key: const ValueKey('bucket-color-field'),
              initialValue: _color,
              decoration: InputDecoration(
                labelText: context.t(EconomieCommon.bucketColor),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final color in colors)
                  DropdownMenuItem(value: color, child: Text(context.t(colorText(color)))),
              ],
              onChanged: (value) => setState(() => _color = value ?? 'sage'),
            ),
            if (_error case final error?) ...[
              const SizedBox(height: Space.sm),
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: Space.lg),
            Row(
              children: [
                if (editing)
                  TextButton(
                    key: const ValueKey('archive-bucket'),
                    onPressed: _archiveOrRestore,
                    child: Text(
                      context.t(
                        widget.category!.archivedAtMs == null
                            ? EconomieCommon.archiveBucket
                            : EconomieCommon.restoreBucket,
                      ),
                    ),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('save-bucket'),
                  onPressed: _saving ? null : _save,
                  child: Text(context.t(EconomieCommon.save)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
