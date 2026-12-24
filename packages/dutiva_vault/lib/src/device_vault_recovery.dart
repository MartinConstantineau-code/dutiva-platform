// Confirmed recovery for a native vault that cannot open. The action is
// deliberately explicit: entries not yet synchronized never reach the server.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Starts fresh on this device after the member confirms. [reset] must move
/// the unreadable copy aside and open the product boot again; on failure it
/// throws and this control reports failure without claiming success.
class DeviceVaultRecoveryButton extends StatefulWidget {
  const DeviceVaultRecoveryButton({super.key, required this.reset, this.primary = true});

  final Future<void> Function() reset;
  final bool primary;

  @override
  State<DeviceVaultRecoveryButton> createState() => _DeviceVaultRecoveryButtonState();
}

class _DeviceVaultRecoveryButtonState extends State<DeviceVaultRecoveryButton> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _ask(BuildContext context) async {
    final title = context.t(FrameText.startFreshDevice);
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(title),
        content: Text(dialogContext.t(FrameText.startFreshDeviceBody)),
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
      await widget.reset();
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = Text(context.t(FrameText.startFreshDevice));
    final button = widget.primary
        ? FilledButton(
            key: const ValueKey('start-fresh-device'),
            onPressed: _busy ? null : () => _ask(context),
            child: label,
          )
        : TextButton(
            key: const ValueKey('start-fresh-device'),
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
            context.t(FrameText.startFreshDeviceFailed),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    );
  }
}
