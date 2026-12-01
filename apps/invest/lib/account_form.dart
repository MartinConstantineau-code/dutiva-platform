// Adding an account, or renaming one (Invest). An account is kept at a
// broker, where the holder's money is: Dutiva records its cash and
// trades, never moves them. A practice one holds no real money. A new
// account starts with no cash (the server keeps every balance); a
// deposit brings its balance in. Both need a connection.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'book.dart';
import 'checkup_forms.dart' show showInvestForm;
import 'failures.dart';
import 'strings.dart';

/// Opens the form for a new account, or for renaming [existing].
Future<void> showAccountForm(BuildContext context, Book book, {Account? existing}) =>
    showInvestForm<void>(context, AccountForm(book: book, existing: existing));

class AccountForm extends StatefulWidget {
  const AccountForm({super.key, required this.book, this.existing});
  final Book book;
  final Account? existing;

  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  String _kind = 'external';
  String _currency = 'CAD';
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || name.characters.length > 80) {
      setState(() => _error = S.accountNameInvalid);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final existing = widget.existing;
    final done = context.t(existing == null ? S.accountAdded : S.accountRenamed);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (existing == null) {
        await widget.book.addAccount(name, _kind, _currency);
      } else {
        await widget.book.renameAccount(existing.id, name);
      }
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done)));
    } on Failure catch (f) {
      if (mounted) {
        setState(
          () => _error = switch (f.code) {
            _ when f.kind == FailureKind.offline => S.accountOffline,
            'account_name' => S.accountNameInvalid,
            _ => failureMessage(f),
          },
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _choice(
    BuildContext context,
    Msg label,
    Map<String, String> options,
    String selected,
    ValueChanged<String> onChanged,
    String key,
  ) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(label), style: TextStyle(color: t.text2)),
          const SizedBox(height: Space.xs),
          SingleChildScrollView(
            key: ValueKey(key),
            scrollDirection: Axis.horizontal,
            child: AdaptiveChoice<String>(
              options: options,
              selected: selected,
              onChanged: _busy ? null : onChanged,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final adding = widget.existing == null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: Text(
              context.t(adding ? S.addAccount : S.renameTitle),
              style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextField(
              key: const ValueKey('account-name'),
              controller: _name,
              autofocus: !adding,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.t(S.accountName),
                hintText: context.t(S.accountNameHint),
              ),
            ),
          ),
          if (adding) ...[
            _choice(
              context,
              S.accountKind,
              {'external': context.t(S.kindExternal), 'paper': context.t(S.practice)},
              _kind,
              (v) => setState(() => _kind = v),
              'account-kind',
            ),
            _choice(
              context,
              S.accountCurrency,
              const {'CAD': 'CAD', 'USD': 'USD'},
              _currency,
              (v) => setState(() => _currency = v),
              'account-currency',
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Text(
                context.t(S.accountNote),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ),
          ],
          if (_error case final e?)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Text(
                context.t(e),
                key: const ValueKey('account-error'),
                style: TextStyle(color: t.neg),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.t(S.cancel)),
              ),
              const SizedBox(width: Space.sm),
              FilledButton(
                key: const ValueKey('account-save'),
                onPressed: _busy ? null : _save,
                child: Text(context.t(S.accountSave)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
