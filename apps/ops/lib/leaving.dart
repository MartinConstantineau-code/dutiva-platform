// Leaving for good, self-serve (AGENTS.md; Ops's DATA_MODEL.md, Closing an
// organization; ARCHITECTURE.md, delete-account): an owner closes the
// organization by typing its name (it closes to every member at once and
// is purged 30 days later unless an owner keeps it), and anyone deletes
// their own account (refused, in words, while they are the only owner of
// an organization that has other members). Both are the server's acts;
// the core checks what it can first.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// Closing the organization: its owner types its name.
class CloseCard extends StatefulWidget {
  const CloseCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<CloseCard> createState() => _CloseCardState();
}

class _CloseCardState extends State<CloseCard> {
  final _name = TextEditingController();
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await w.closeOrganization(_name.text);
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.workspace.active;
    if (m == null) return const SizedBox.shrink();
    final t = DutivaTokens.of(context);
    final owner = m.role == 'owner';
    return OpsCard(
      key: const ValueKey('close-card'),
      title: context.t(OpsLeaving.closeTitle),
      children: [
        Quiet(context.t(OpsLeaving.closeBody)),
        const SizedBox(height: Space.sm),
        if (!owner)
          Quiet(context.t(OpsLeaving.closeOwners))
        else ...[
          TextField(
            key: const ValueKey('close-name'),
            controller: _name,
            decoration: InputDecoration(
              labelText: context.tf(OpsLeaving.typeName, {'name': m.name}),
            ),
            onSubmitted: (_) => _close(),
          ),
          if (_error != null) FormError(context.t(_error!)),
          const SizedBox(height: Space.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              key: const ValueKey('close-org'),
              style: OutlinedButton.styleFrom(foregroundColor: t.neg),
              onPressed: _busy ? null : _close,
              child: Text(context.t(OpsLeaving.closeAction)),
            ),
          ),
        ],
      ],
    );
  }
}

/// Deleting the member's own account.
class DeleteAccountCard extends StatefulWidget {
  const DeleteAccountCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<DeleteAccountCard> createState() => _DeleteAccountCardState();
}

class _DeleteAccountCardState extends State<DeleteAccountCard> {
  Msg? _error;

  /// The organizations a `last_owner` refusal names, by name.
  List<String> _blockers = const [];
  bool _busy = false;

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final finishing = context.t(ErasureText.serverFinishing);
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(OpsLeaving.deleteAsk)),
        content: Text(c.t(OpsLeaving.deleteBody)),
        actions: [
          TextButton(
            key: const ValueKey('delete-account-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(OpsCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('delete-account-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(OpsLeaving.deleteAction)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _blockers = const [];
    });
    try {
      await widget.workspace.deleteAccount();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (f.code == 'delete_incomplete') {
        // The workspace is already signed out, so this card is leaving the
        // tree; the snack bar is rooted above that transition.
        messenger.showSnackBar(SnackBar(content: Text(finishing)));
        return;
      }
      final lastOwner = f.code == 'last_owner';
      final names = lastOwner ? await widget.workspace.deleteAccountBlockers() : const <String>[];
      if (mounted) {
        setState(() {
          _error = lastOwner ? OpsLeaving.lastOwner : failureWords(f);
          _blockers = names;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OpsCard(
    key: const ValueKey('delete-account-card'),
    title: context.t(OpsLeaving.deleteTitle),
    children: [
      Quiet(context.t(OpsLeaving.deleteBody)),
      if (_error != null) FormError(context.t(_error!)),
      if (_blockers.isNotEmpty)
        FormError(
          context.tf(OpsLeaving.lastOwnerOf, {'names': _blockers.join(', ')}),
          key: const ValueKey('delete-account-blockers'),
        ),
      const SizedBox(height: Space.sm),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          key: const ValueKey('delete-account'),
          style: OutlinedButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
          onPressed: _busy ? null : _delete,
          child: Text(context.t(OpsLeaving.deleteTitle)),
        ),
      ),
    ],
  );
}
