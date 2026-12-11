import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'amounts.dart';
import 'book.dart';
import 'failures.dart';
import 'strings.dart';

/// Opens the record form: a bottom sheet on phones, a dialog on wide windows.
Future<void> showRecordSheet(BuildContext context, Book book, Account account) {
  final form = _RecordForm(book: book, account: account);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: form),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    // Above the tab bar, as a sheet covers the screen on the platform.
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    // The sheet's own context: the caller's does not rebuild the sheet when
    // the keyboard opens, which left the form under the keyboard.
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      // Clear of the system's navigation bar when the keyboard is closed.
      child: SafeArea(top: false, child: SingleChildScrollView(child: form)),
    ),
  );
}

class _RecordForm extends StatefulWidget {
  const _RecordForm({required this.book, required this.account});
  final Book book;
  final Account account;

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  CashMove _kind = CashMove.deposit;
  bool _busy = false;
  Msg? _error;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final note = _note.text.trim();
      await widget.book.record(widget.account.id, _kind, _amount.text, note.isEmpty ? null : note);
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      setState(() => _error = failureMessage(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final a = widget.account;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(S.record), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.xs),
            Text(
              '${a.name} · ${shownMoney(context, widget.book, a.projectedBalance, a.currency)}',
              style: dataStyle(color: t.text2),
            ),
            const SizedBox(height: Space.lg),
            AdaptiveChoice<CashMove>(
              options: {
                CashMove.deposit: context.t(S.deposit),
                CashMove.withdrawal: context.t(S.withdrawal),
              },
              selected: _kind,
              onChanged: _busy ? null : (k) => setState(() => _kind = k),
            ),
            const SizedBox(height: Space.lg),
            TextField(
              controller: _amount,
              enabled: !_busy,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.next,
              style: dataStyle(size: TypeScale.input),
              decoration: InputDecoration(labelText: context.t(S.amount), suffixText: a.currency),
            ),
            const SizedBox(height: Space.md),
            TextField(
              controller: _note,
              enabled: !_busy,
              maxLength: 200,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _busy ? null : _save(),
              decoration: InputDecoration(labelText: context.t(S.note)),
            ),
            if (_error != null) ...[
              Text(context.t(_error!), style: TextStyle(color: t.neg)),
              const SizedBox(height: Space.md),
            ],
            const SizedBox(height: Space.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: Text(context.t(S.cancel)),
                ),
                const SizedBox(width: Space.sm),
                FilledButton(onPressed: _busy ? null : _save, child: Text(context.t(S.save))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
