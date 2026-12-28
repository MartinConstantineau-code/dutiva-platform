// Endpoint-neutral encrypted-sync device inventory. The same workspace/core
// surface serves the reference hosted profile and portable endpoints; this
// section only reads inventory and forwards exact rename/revoke operations.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class HostedDeviceSection extends StatefulWidget {
  const HostedDeviceSection({
    super.key,
    required this.workspace,
    required this.currentDeviceId,
    this.reloadToken = 0,
  });

  final Workspace workspace;
  final String currentDeviceId;
  final int reloadToken;

  @override
  State<HostedDeviceSection> createState() => _HostedDeviceSectionState();
}

class _HostedDeviceSectionState extends State<HostedDeviceSection> {
  Future<List<LibraryDevice>>? _devices;
  String? _devicesFor;
  var _loadedToken = -1;

  void _reload() {
    setState(() {
      _devices = null;
      _devicesFor = null;
    });
  }

  Future<void> _renameDevice(LibraryDevice device) async {
    final renamed = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => _RenameDeviceDialog(workspace: widget.workspace, device: device),
    );
    if (renamed == true && mounted) {
      _reload();
      say(context, context.t(LibraryCommon.saved));
    }
  }

  Future<void> _revokeDevice(LibraryDevice device) async {
    final revoked = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => _RevokeDeviceDialog(workspace: widget.workspace, device: device),
    );
    if (revoked == true && mounted) {
      _reload();
      say(context, context.t(LibraryShelf.deviceRegistrationRevoked));
    }
  }

  Widget _deviceList(BuildContext context) => FutureBuilder<List<LibraryDevice>>(
    future: _devices,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(
          context.t(LibraryCommon.hostedDevicesError),
          key: const ValueKey('hosted-devices-error'),
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: DutivaTokens.of(context).neg),
        );
      }
      final devices = snapshot.data;
      if (devices == null) {
        return const Padding(
          padding: EdgeInsets.all(Space.md),
          child: Center(child: CircularProgressIndicator.adaptive(strokeWidth: 2)),
        );
      }
      return Column(
        children: [
          for (final device in devices)
            ListTile(
              key: ValueKey('hosted-device-${device.id}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                LucideIcons.monitorSmartphone,
                color: device.revoked
                    ? DutivaTokens.of(context).text3
                    : DutivaTokens.of(context).text2,
              ),
              title: Text(device.label),
              subtitle: switch ((device.id == widget.currentDeviceId, device.revoked)) {
                (true, true) => Text(
                  '${context.t(LibraryCommon.thisDevice)} · ${context.t(LibraryCommon.hostedDeviceRevoked)}',
                ),
                (true, false) => Text(context.t(LibraryCommon.thisDevice)),
                (false, true) => Text(context.t(LibraryCommon.hostedDeviceRevoked)),
                (false, false) => null,
              },
              trailing: device.revoked
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('rename-device-${device.id}'),
                          tooltip: context.t(LibraryShelf.rename),
                          onPressed: () => _renameDevice(device),
                          icon: const Icon(LucideIcons.pencil),
                        ),
                        if (device.id != widget.currentDeviceId)
                          IconButton(
                            key: ValueKey('revoke-device-${device.id}'),
                            tooltip: context.t(LibraryShelf.revokeDevice),
                            onPressed: () => _revokeDevice(device),
                            icon: Icon(LucideIcons.ban, color: DutivaTokens.of(context).neg),
                          ),
                      ],
                    ),
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    if (_devicesFor != widget.currentDeviceId || _loadedToken != widget.reloadToken) {
      _devicesFor = widget.currentDeviceId;
      _loadedToken = widget.reloadToken;
      _devices = widget.workspace.hostedDevices();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(LibraryCommon.hostedDevicesTitle),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        _deviceList(context),
      ],
    );
  }
}

class _RevokeDeviceDialog extends StatefulWidget {
  const _RevokeDeviceDialog({required this.workspace, required this.device});
  final Workspace workspace;
  final LibraryDevice device;

  @override
  State<_RevokeDeviceDialog> createState() => _RevokeDeviceDialogState();
}

class _RevokeDeviceDialogState extends State<_RevokeDeviceDialog> {
  var _busy = false;
  Msg? _error;

  Future<void> _revoke() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.revokeHostedDevice(widget.device.id);
      Feel.commit();
      if (mounted) Navigator.pop(context, true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failureWords(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.tf(LibraryShelf.revokeDeviceTitle, {'name': widget.device.label})),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.t(LibraryShelf.revokeDeviceBody)),
        if (_error != null) ...[
          const SizedBox(height: Space.sm),
          Text(
            context.t(_error!),
            key: const ValueKey('revoke-device-error'),
            style: TextStyle(color: DutivaTokens.of(context).neg),
          ),
        ],
      ],
    ),
    actions: [
      TextButton(
        key: const ValueKey('revoke-device-cancel'),
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: Text(context.t(LibraryCommon.cancel)),
      ),
      FilledButton(
        key: const ValueKey('revoke-device-confirm'),
        onPressed: _busy ? null : _revoke,
        child: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              )
            : Text(context.t(LibraryShelf.revokeDeviceConfirm)),
      ),
    ],
  );
}

class _RenameDeviceDialog extends StatefulWidget {
  const _RenameDeviceDialog({required this.workspace, required this.device});
  final Workspace workspace;
  final LibraryDevice device;

  @override
  State<_RenameDeviceDialog> createState() => _RenameDeviceDialogState();
}

class _RenameDeviceDialogState extends State<_RenameDeviceDialog> {
  late final _label = TextEditingController(text: widget.device.label);
  var _busy = false;
  Msg? _error;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.workspace.renameHostedDevice(widget.device.id, _label.text.trim());
      Feel.commit();
      if (mounted) Navigator.pop(context, true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = failureWords(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.t(LibraryShelf.rename)),
    content: TextField(
      key: const ValueKey('rename-device-label'),
      controller: _label,
      autofocus: true,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: context.t(LibraryCommon.deviceName),
        errorText: _error == null ? null : context.t(_error!),
      ),
      onSubmitted: (_) => _busy ? null : _save(),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: Text(context.t(LibraryCommon.cancel)),
      ),
      FilledButton(
        key: const ValueKey('rename-device-save'),
        onPressed: _busy ? null : _save,
        child: Text(context.t(LibraryCommon.save)),
      ),
    ],
  );
}
