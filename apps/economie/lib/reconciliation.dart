// Friendly account-check surfaces. The member supplies presently observed
// truth; the core owns cutoff validation, exact differences and history.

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

/// Opens the presently observed balance check for one account.
Future<void> showReconcileSheet(BuildContext context, Workspace workspace, Account account) =>
    showModalBottomSheet<void>(
      sheetAnimationStyle: motionStyle(context),
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ReconcileSheet(workspace: workspace, account: account),
    );

class ReconcileSheet extends StatefulWidget {
  const ReconcileSheet({super.key, required this.workspace, required this.account});

  final Workspace workspace;
  final Account account;

  @override
  State<ReconcileSheet> createState() => _ReconcileSheetState();
}

class _ReconcileSheetState extends State<ReconcileSheet> {
  final TextEditingController _amount = TextEditingController();
  String? _error;
  bool _busy = false;
  int? _difference;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    int observed;
    try {
      observed = await widget.workspace.core.parseSignedAmountMinor(_amount.text.trim(), 2);
    } on Object {
      setState(() => _error = context.t(EconomieCommon.invalidAmount));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final timezone = await widget.workspace.core.deviceTimezone();
      if (timezone == null || timezone.isEmpty) throw const FormatException('timezone unavailable');
      final now = DateTime.now().millisecondsSinceEpoch;
      final today = await widget.workspace.core.civilDate(now, timezone);
      final difference = await widget.workspace.core.reconcileAccount(
        ReconcileAccount(
          operationId: newOperationId(),
          accountId: widget.account.id,
          actualBalanceMinor: observed,
          reconciledAtMs: now,
          reconciledOn: today,
          nowMs: now,
        ),
      );
      await widget.workspace.reload();
      Feel.commit();
      if (mounted) {
        setState(() {
          _busy = false;
          _difference = difference;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.t(EconomieCommon.checkSaveFailed);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final difference = _difference;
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
                context.t(EconomieCommon.checkAccountTitle),
                style: TextStyle(
                  fontSize: TypeScale.title,
                  fontWeight: FontWeight.w700,
                  color: EconomieTokens.of(context).text1,
                ),
              ),
              const SizedBox(height: Space.sm),
              Text(widget.account.name),
              const SizedBox(height: Space.sm),
              Quiet(context.t(EconomieCommon.checkAccountBody)),
              if (difference != null) ...[
                const SizedBox(height: Space.lg),
                Quiet(
                  difference == 0
                      ? context.t(EconomieCommon.checkMatched)
                      : context.tf(EconomieCommon.checkAdjusted, {
                          'difference': moneyText(context, difference, widget.account.currency),
                        }),
                ),
                const SizedBox(height: Space.lg),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const ValueKey('close-check-result'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(context.t(EconomieCommon.close)),
                  ),
                ),
              ] else ...[
                const SizedBox(height: Space.lg),
                TextField(
                  key: const ValueKey('observed-balance-field'),
                  controller: _amount,
                  decoration: InputDecoration(
                    labelText: context.t(EconomieCommon.observedBalance),
                    hintText: context.t(EconomieCommon.amountHint),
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
                    key: const ValueKey('save-account-check'),
                    onPressed: _busy ? null : _save,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.check),
                    label: Text(context.t(EconomieCommon.saveCheck)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the exact check-history list for one account.
Future<void> showReconciliationHistorySheet(
  BuildContext context,
  Workspace workspace,
  Account account,
) => showModalBottomSheet<void>(
  sheetAnimationStyle: motionStyle(context),
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => ReconciliationHistorySheet(workspace: workspace, account: account),
);

class ReconciliationHistorySheet extends StatelessWidget {
  const ReconciliationHistorySheet({super.key, required this.workspace, required this.account});

  final Workspace workspace;
  final Account account;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: FutureBuilder<List<ReconciliationRow>>(
        future: workspace.core.reconciliations(account.id, 50),
        builder: (context, snapshot) {
          final rows = snapshot.data;
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.t(EconomieCommon.checkHistory),
                  style: TextStyle(
                    fontSize: TypeScale.title,
                    fontWeight: FontWeight.w700,
                    color: EconomieTokens.of(context).text1,
                  ),
                ),
                const SizedBox(height: Space.sm),
                Text(account.name),
                const SizedBox(height: Space.lg),
                if (rows == null)
                  const Center(child: CircularProgressIndicator())
                else if (rows.isEmpty)
                  Quiet(context.t(EconomieCommon.noCheckHistory))
                else
                  for (final row in rows)
                    ListTile(
                      key: ValueKey('reconciliation-${row.id}'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(LucideIcons.scale),
                      title: Text(displayDate(context, row.reconciledOn)),
                      subtitle: Text(
                        '${context.t(EconomieCommon.ledgerWas)} ${moneyText(context, row.previousBalanceMinor, account.currency)} · '
                        '${context.t(EconomieCommon.observedWas)} ${moneyText(context, row.actualBalanceMinor, account.currency)}',
                      ),
                      trailing: Text(
                        moneyText(context, row.differenceMinor, account.currency),
                        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
