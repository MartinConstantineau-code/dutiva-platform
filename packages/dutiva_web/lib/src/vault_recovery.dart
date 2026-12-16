// Confirmed recovery for a browser vault that cannot open. The action is
// deliberately explicit: entries not yet synchronized never reach the server.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'web_vault_web.dart' if (dart.library.io) 'web_vault_stub.dart';

/// Removes one product's unreadable browser vault after the member confirms.
/// Tests may inject [reset]; production uses [resetWebVault].
class VaultRecoveryButton extends StatefulWidget {
  const VaultRecoveryButton({super.key, required this.vaultName, this.primary = true, this.reset});

  final String vaultName;
  final bool primary;
  final Future<void> Function(String name)? reset;

  @override
  State<VaultRecoveryButton> createState() => _VaultRecoveryButtonState();
}

class _VaultRecoveryButtonState extends State<VaultRecoveryButton> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _ask(BuildContext context) async {
    final title = context.t(FrameText.startFreshBrowser);
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(title),
        content: Text(dialogContext.t(FrameText.startFreshBrowserBody)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.t(FrameText.cancel)),
          ),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(title)),
        ],
      ),
    );
    if (ok != true || !context.mounted || !mounted) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await (widget.reset ?? resetWebVault)(widget.vaultName);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = Text(context.t(FrameText.startFreshBrowser));
    final button = widget.primary
        ? FilledButton(
            key: const ValueKey('start-fresh'),
            onPressed: _busy ? null : () => _ask(context),
            child: label,
          )
        : TextButton(
            key: const ValueKey('start-fresh'),
            onPressed: _busy ? null : () => _ask(context),
            child: label,
          );
    if (!_failed) return button;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        button,
        const SizedBox(height: Space.sm),
        Semantics(
          liveRegion: true,
          child: Text(
            context.t(FrameText.startFreshBrowserFailed),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    );
  }
}
