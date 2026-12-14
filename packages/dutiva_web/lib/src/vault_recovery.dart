// Confirmed recovery for a browser vault that cannot open. The action is
// deliberately explicit: entries not yet synchronized never reach the server.

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'web_vault_web.dart' if (dart.library.io) 'web_vault_stub.dart';

/// Removes one product's unreadable browser vault after the member confirms.
/// Tests may inject [reset]; production uses [resetWebVault].
class VaultRecoveryButton extends StatelessWidget {
  const VaultRecoveryButton({super.key, required this.vaultName, this.primary = true, this.reset});

  final String vaultName;
  final bool primary;
  final Future<void> Function(String name)? reset;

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
    if (ok != true || !context.mounted) return;
    await (reset ?? resetWebVault)(vaultName);
  }

  @override
  Widget build(BuildContext context) {
    final label = Text(context.t(FrameText.startFreshBrowser));
    return primary
        ? FilledButton(
            key: const ValueKey('start-fresh'),
            onPressed: () => _ask(context),
            child: label,
          )
        : TextButton(
            key: const ValueKey('start-fresh'),
            onPressed: () => _ask(context),
            child: label,
          );
  }
}
