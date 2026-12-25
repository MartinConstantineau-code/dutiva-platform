// An organization's own deletion (ADR-0020; self-serve): its owner deletes
// it without asking anyone at Dutiva. The server decides: the organization
// closes to every member at once and is purged after 30 days unless an
// owner keeps it. Online only; the core checks the role and the name first.

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'care.dart' show ExportScreen;
import 'core_port.dart';
import 'screens.dart';
import 'settings.dart' show BillingScreen;
import 'sign_in.dart' show FormError;
import 'workspace.dart';

/// The words for a refusal, by the core's code.
Msg closeFailure(Failure f) => switch (f) {
  Failure(kind: FailureKind.offline) => HrClose.offline,
  Failure(code: 'wrong_name') => HrClose.wrongName,
  Failure(code: 'not_allowed') => HrClose.notOwner,
  Failure(code: 'billing_active') => HrClose.billingActive,
  Failure(code: 'legal_hold') => HrClose.legalHold,
  Failure(code: 'already_requested') => HrClose.alreadyAsked,
  Failure(code: 'too_late') => HrClose.tooLate,
  _ => HrClose.failed,
};

/// A purge time as the local day it falls on.
String _day(BuildContext context, String at) {
  final t = DateTime.tryParse(at)?.toLocal();
  if (t == null) return at;
  final iso =
      '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';
  return formatDay(iso, french: context.isFrench);
}

class CloseOrganizationScreen extends StatefulWidget {
  const CloseOrganizationScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<CloseOrganizationScreen> createState() => _CloseOrganizationScreenState();
}

class _CloseOrganizationScreenState extends State<CloseOrganizationScreen> {
  final _name = TextEditingController();
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.closeOrganization(_name.text);
      Feel.commit();
      // The organization is gone from this device: back to the start.
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = closeFailure(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final name = widget.workspace.active?.organizationName ?? '';
    final ready = !_busy && _name.text.trim().isNotEmpty;
    void open(Widget Function() page) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page()));
    return DutivaPage(
      title: context.t(HrClose.title),
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Quiet(context.t(HrClose.intro)),
        const SizedBox(height: Space.md),
        HrCard(
          title: context.t(HrClose.whatHappens),
          children: [
            for (final m in [HrClose.closesNow, HrClose.purgedLater, HrClose.kept])
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Text(context.t(m)),
              ),
          ],
        ),
        Quiet(context.t(HrClose.exportFirst)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('close-export'),
            icon: const Icon(LucideIcons.download),
            label: Text(context.t(HrClose.exportLink)),
            onPressed: () => open(() => ExportScreen(workspace: widget.workspace)),
          ),
        ),
        const SizedBox(height: Space.md),
        // The name to type, in full above the field: a label would
        // be cut short on a phone, the name with it.
        Text(context.tf(HrClose.confirmLabel, {'name': name})),
        const SizedBox(height: Space.sm),
        TextField(
          key: const ValueKey('close-name'),
          controller: _name,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: context.t(HrAccess.orgName)),
          onChanged: (_) => setState(() => _error = null),
        ),
        if (_error != null) FormError(context.t(_error!)),
        if (_error == HrClose.billingActive)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('close-billing'),
              onPressed: () => open(() => BillingScreen(workspace: widget.workspace)),
              child: Text(context.t(HrClose.billingLink)),
            ),
          ),
        const SizedBox(height: Space.lg),
        // The error colour as text and edge: its contrast on the
        // page is the one the theme already holds for error lines.
        OutlinedButton.icon(
          key: const ValueKey('close-submit'),
          style: OutlinedButton.styleFrom(
            foregroundColor: t.neg,
            // Red only when it can be pressed.
            side: BorderSide(color: ready ? t.neg : t.line),
          ),
          icon: const Icon(LucideIcons.trash2),
          label: Text(context.t(HrClose.submit)),
          onPressed: ready ? _close : null,
        ),
      ],
    );
  }
}

/// Leaving the active organization: asked first, then gone from here.
class LeaveLink extends StatefulWidget {
  const LeaveLink({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<LeaveLink> createState() => _LeaveLinkState();
}

class _LeaveLinkState extends State<LeaveLink> {
  Msg? _error;

  Future<void> _leave() async {
    final name = widget.workspace.active?.organizationName ?? '';
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (context) => AlertDialog.adaptive(
        title: Text(context.tf(HrLeave.confirmTitle, {'name': name})),
        content: Text(context.t(HrLeave.confirmBody)),
        actions: [
          TextButton(
            key: const ValueKey('leave-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.t(HrLeave.cancel)),
          ),
          TextButton(
            key: const ValueKey('leave-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.t(HrLeave.confirm)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _error = null);
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.leaveOrganization();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(
        () => _error = switch (f) {
          Failure(kind: FailureKind.offline) => HrLeave.offline,
          Failure(code: 'last_owner') => HrLeave.lastOwner,
          _ => HrLeave.failed,
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        key: const ValueKey('open-leave-organization'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(LucideIcons.logOut),
        title: Text(context.t(HrLeave.link)),
        onTap: _leave,
      ),
      if (_error != null) FormError(context.t(_error!)),
    ],
  );
}

/// Deleting the person's own HR/Careers account: confirmed, then the
/// device is signed out. Organization-owned records stay behind.
class DeleteAccountLink extends StatefulWidget {
  const DeleteAccountLink({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<DeleteAccountLink> createState() => _DeleteAccountLinkState();
}

class _DeleteAccountLinkState extends State<DeleteAccountLink> {
  Msg? _error;

  Future<void> _delete() async {
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (context) => AlertDialog.adaptive(
        title: Text(context.t(HrCare.deleteAccountAsk)),
        content: Text(context.t(HrCare.deleteAccountBody)),
        actions: [
          TextButton(
            key: const ValueKey('delete-account-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.t(HrAccess.cancel)),
          ),
          TextButton(
            key: const ValueKey('delete-account-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.t(HrCare.deleteAccount)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _error = null);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.workspace.deleteAccount();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (!mounted) return;
      if (f.code == 'delete_incomplete') {
        // The workspace is already signed out, so this card is leaving the
        // tree; the snack bar is rooted above that transition.
        messenger.showSnackBar(SnackBar(content: Text(context.t(ErasureText.serverFinishing))));
        return;
      }
      setState(
        () => _error = switch (f) {
          Failure(kind: FailureKind.offline) => HrClose.offline,
          Failure(code: 'last_owner') => HrCare.deleteAccountLastOwner,
          _ => HrClose.failed,
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        key: const ValueKey('open-delete-account'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(LucideIcons.userX),
        title: Text(context.t(HrCare.deleteAccount)),
        onTap: _delete,
      ),
      if (_error != null) FormError(context.t(_error!)),
    ],
  );
}

/// The organizations the signed-in owner asked to delete, each with the
/// day it goes and a way to keep it. Nothing when there are none.
class ClosingOrganizations extends StatefulWidget {
  const ClosingOrganizations({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<ClosingOrganizations> createState() => _ClosingOrganizationsState();
}

class _ClosingOrganizationsState extends State<ClosingOrganizations> {
  String _busy = '';
  Msg? _error;
  String? _kept;

  Future<void> _keep(HrClosingOrganization o) async {
    setState(() {
      _busy = o.organizationId;
      _error = null;
    });
    try {
      await widget.workspace.keepOrganization(o.organizationId);
      Feel.commit();
      if (mounted) setState(() => _kept = o.name);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = closeFailure(f));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final closing = widget.workspace.closing;
      if (closing.isEmpty && _kept == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final o in closing)
            Padding(
              key: ValueKey('closing-${o.organizationId}'),
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.tf(HrClose.closing, {
                      'name': o.name,
                      'date': _day(context, o.purgeAfter),
                    }),
                  ),
                  const SizedBox(height: Space.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      key: ValueKey('keep-${o.organizationId}'),
                      onPressed: _busy.isEmpty ? () => _keep(o) : null,
                      child: Text(context.t(HrClose.keep)),
                    ),
                  ),
                ],
              ),
            ),
          if (_error != null) FormError(context.t(_error!)),
          if (_kept case final name?)
            Semantics(liveRegion: true, child: Quiet(context.tf(HrClose.keptBack, {'name': name}))),
          const SizedBox(height: Space.md),
        ],
      );
    },
  );
}
