// Dutiva-hosted encrypted sync: sign-in and this device's activation. The
// core owns the session, label rules and exact registration ciphertext; the
// screen only collects the email, code and label and shows the vault's state.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class HostedScreen extends StatefulWidget {
  const HostedScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<HostedScreen> createState() => _HostedScreenState();
}

class _HostedScreenState extends State<HostedScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _label = TextEditingController();
  var _sent = false;
  var _busy = false;
  var _seeded = false;
  Future<List<LibraryDevice>>? _devices;
  String? _devicesFor;
  Msg? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seeded) {
      _label.text =
          widget.workspace.hostedRegistration?.label ?? context.t(LibraryCommon.thisDevice);
      _seeded = true;
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _label.dispose();
    super.dispose();
  }

  Msg _failure(Object e) => switch (e) {
    Failure(kind: FailureKind.rejected, code: 'rate_limited') => LibraryCommon.tooMany,
    Failure(kind: FailureKind.rejected, code: 'bad_email') => LibraryCommon.badEmail,
    Failure(kind: FailureKind.rejected, code: 'bad_code' || 'otp_expired') =>
      LibraryCommon.badSignInCode,
    _ => failureWords(e),
  };

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on Object catch (e) {
      if (mounted) setState(() => _error = _failure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      throw const Failure(kind: FailureKind.rejected, code: 'bad_email');
    }
    await widget.workspace.requestHostedCode(email);
    if (mounted) setState(() => _sent = true);
  });

  Future<void> _activate() => _run(() async {
    if (_label.text.trim().isEmpty) {
      throw const Failure(kind: FailureKind.invalidShelf, code: 'bad_label');
    }
    await widget.workspace.activateHosted(
      _email.text.trim(),
      _code.text.trim(),
      _label.text.trim(),
    );
    if (mounted) Feel.commit();
  });

  Future<void> _finish() => _run(() async {
    await widget.workspace.finishHostedRegistration(_label.text.trim());
    if (mounted) Feel.commit();
  });

  String _items(BuildContext context, int count) => switch (count) {
    0 => context.t(LibraryCommon.itemCountNone),
    1 => context.tf(LibraryCommon.itemOne, {'n': '1'}),
    _ => context.tf(LibraryCommon.itemMany, {'n': '$count'}),
  };

  Future<void> _signOut() => _run(() async {
    final summary = await widget.workspace.hostedSignOutSummary();
    if (!mounted) return;
    final yes = await confirm(
      context,
      title: context.t(LibraryCommon.hostedSignOutTitle),
      body: context.tf(LibraryCommon.hostedSignOutBody, {
        'device': _items(context, summary.deviceItems),
        'own': _items(context, summary.ownItems),
        'synced': _items(context, summary.syncedItems),
        'waiting': '${summary.waitingWork}',
      }),
      yes: context.t(LibraryCommon.hostedSignOut),
    );
    if (!yes) return;
    await widget.workspace.hostedSignOut();
    if (mounted) {
      setState(() {
        _devicesFor = null;
        _devices = null;
        _sent = false;
        _code.clear();
      });
      say(context, context.t(LibraryCommon.hostedSignOutDone));
    }
  });

  Future<void> _erase() => _run(() async {
    final summary = await widget.workspace.hostedSignOutSummary();
    if (!mounted) return;
    final yes = await confirm(
      context,
      title: context.t(LibraryCommon.hostedEraseTitle),
      body: context.tf(LibraryCommon.hostedEraseBody, {
        'device': _items(context, summary.deviceItems),
        'own': _items(context, summary.ownItems),
        'synced': _items(context, summary.syncedItems),
      }),
      yes: context.t(LibraryCommon.hostedErase),
      destructive: true,
    );
    if (!yes) return;
    final result = await widget.workspace.eraseHostedAccount();
    if (mounted) {
      setState(() {
        _devicesFor = null;
        _devices = null;
        _sent = false;
        _code.clear();
      });
      say(
        context,
        context.t(
          result.complete
              ? LibraryCommon.hostedEraseDone
              : result.deviceFinished
              ? LibraryCommon.hostedEraseServerFinishing
              : LibraryCommon.hostedEraseDeviceFinishing,
        ),
      );
    }
  });

  Future<void> _sync() => _run(() async {
    final pass = await widget.workspace.hostedSyncNow();
    if (mounted) {
      // Manual sync is also the person-visible retry for this account's
      // device inventory; revocation or a second device may have changed it.
      setState(() => _devicesFor = null);
      say(
        context,
        context.t(
          pass.complete
              ? LibraryCommon.hostedSyncDone
              : widget.workspace.hostedLargeUploadsWaiting
              ? LibraryCommon.hostedLargeWaiting
              : LibraryCommon.hostedSyncWaiting,
        ),
      );
    }
  });

  InputDecoration _decoration(Msg label, [Msg? hint]) => InputDecoration(
    labelText: context.t(label),
    helperText: hint == null ? null : context.t(hint),
  );

  Future<void> _renameDevice(LibraryDevice device) async {
    final renamed = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => _RenameDeviceDialog(workspace: widget.workspace, device: device),
    );
    if (renamed == true && mounted) {
      setState(() {
        _devicesFor = null;
        _devices = null;
      });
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
      setState(() {
        _devicesFor = null;
        _devices = null;
      });
      say(context, context.t(LibraryShelf.deviceRegistrationRevoked));
    }
  }

  Widget _deviceList(BuildContext context, String currentId) => FutureBuilder<List<LibraryDevice>>(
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
              subtitle: switch ((device.id == currentId, device.revoked)) {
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
                        if (device.id != currentId)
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final email = w.hostedEmail;
      final registration = w.hostedRegistration;
      final active = w.hostedActive;
      if (active && registration != null) {
        final id = registration.id;
        if (_devicesFor != id) {
          _devicesFor = id;
          _devices = w.hostedDevices();
        }
      } else {
        _devicesFor = null;
        _devices = null;
      }
      return LibraryScreen(
        title: context.t(LibraryCommon.hostedSync),
        children: [
          Quiet(context.t(LibraryCommon.hostedIntro)),
          const SizedBox(height: Space.sm),
          Quiet(context.t(LibraryCommon.hostedChoice)),
          const SizedBox(height: Space.lg),
          if (active && registration != null) ...[
            ListTile(
              key: const ValueKey('hosted-active'),
              leading: Icon(LucideIcons.cloud, color: DutivaTokens.of(context).status('good')),
              title: Text(context.t(LibraryCommon.hostedOn)),
              subtitle: Text(
                '${context.tf(LibraryCommon.hostedSignedIn, {'email': email!})}\n'
                '${context.tf(LibraryCommon.hostedDeviceLine, {'label': registration.label})}',
              ),
            ),
            if (w.hostedUsage case final usage?)
              ListTile(
                key: const ValueKey('hosted-usage'),
                leading: const Icon(LucideIcons.hardDrive),
                title: Text(context.t(LibraryCommon.hostedStorage)),
                subtitle: Text(
                  '${context.tf(LibraryCommon.hostedStorageLine, {'used': formatBytes(usage.storedBytes.toInt(), french: context.isFrench), 'allowance': formatBytes(usage.allowanceBytes.toInt(), french: context.isFrench)})}\n'
                  '${context.tf(LibraryCommon.hostedMetadataLine, {'metadata': formatBytes(usage.metadataBytes.toInt(), french: context.isFrench)})}',
                ),
              )
            else if (w.hostedUsageUnavailable)
              ListTile(
                key: const ValueKey('hosted-usage-unavailable'),
                leading: Icon(
                  LucideIcons.triangleAlert,
                  color: DutivaTokens.of(context).status('partial'),
                ),
                title: Text(context.t(LibraryCommon.hostedStorage)),
                subtitle: Text(context.t(LibraryCommon.hostedStorageUnavailable)),
              ),
            const SizedBox(height: Space.md),
            FilledButton.icon(
              key: const ValueKey('hosted-sync-now'),
              onPressed: _busy ? null : _sync,
              icon: const Icon(LucideIcons.refreshCw),
              label: Text(context.t(LibraryCommon.ownSyncNow)),
            ),
            const SizedBox(height: Space.sm),
            TextButton(
              key: const ValueKey('hosted-sign-out'),
              onPressed: _busy ? null : _signOut,
              child: Text(context.t(LibraryCommon.hostedSignOut)),
            ),
            const SizedBox(height: Space.xl),
            Text(
              context.t(LibraryCommon.hostedDevicesTitle),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            _deviceList(context, registration.id),
            const SizedBox(height: Space.xl),
            TextButton(
              key: const ValueKey('hosted-erase-account'),
              onPressed: _busy ? null : _erase,
              child: Text(
                context.t(LibraryCommon.hostedErase),
                style: TextStyle(color: DutivaTokens.of(context).neg),
              ),
            ),
          ] else if (email != null) ...[
            ListTile(
              key: const ValueKey('hosted-pending'),
              leading: Icon(
                LucideIcons.triangleAlert,
                color: DutivaTokens.of(context).status('partial'),
              ),
              title: Text(context.t(LibraryCommon.hostedPending)),
              subtitle: Text(context.t(LibraryCommon.hostedPendingBody)),
            ),
            if (registration == null) ...[
              const SizedBox(height: Space.md),
              TextField(
                key: const ValueKey('device-label'),
                controller: _label,
                textCapitalization: TextCapitalization.words,
                decoration: _decoration(LibraryCommon.deviceName, LibraryCommon.deviceNameHint),
              ),
            ],
            const SizedBox(height: Space.lg),
            FilledButton(
              key: const ValueKey('finish-hosted'),
              onPressed: _busy ? null : _finish,
              child: Text(context.t(LibraryCommon.finishHostedSetup)),
            ),
            const SizedBox(height: Space.sm),
            TextButton(
              key: const ValueKey('hosted-sign-out'),
              onPressed: _busy ? null : _signOut,
              child: Text(context.t(LibraryCommon.hostedSignOut)),
            ),
            const SizedBox(height: Space.sm),
            TextButton(
              key: const ValueKey('hosted-erase-account'),
              onPressed: _busy ? null : _erase,
              child: Text(
                context.t(LibraryCommon.hostedErase),
                style: TextStyle(color: DutivaTokens.of(context).neg),
              ),
            ),
          ] else if (!_sent) ...[
            TextField(
              key: const ValueKey('hosted-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              decoration: _decoration(LibraryCommon.email),
            ),
            const SizedBox(height: Space.lg),
            FilledButton(
              key: const ValueKey('send-hosted-code'),
              onPressed: _busy ? null : _send,
              child: Text(context.t(LibraryCommon.sendCode)),
            ),
          ] else ...[
            Text(
              context.t(LibraryCommon.codeTitle),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: Space.xs),
            Quiet(context.tf(LibraryCommon.codeIntro, {'email': _email.text.trim()})),
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('hosted-code'),
              controller: _code,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: _decoration(LibraryCommon.code),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('device-label'),
              controller: _label,
              textCapitalization: TextCapitalization.words,
              decoration: _decoration(LibraryCommon.deviceName, LibraryCommon.deviceNameHint),
            ),
            const SizedBox(height: Space.lg),
            FilledButton(
              key: const ValueKey('activate-hosted'),
              onPressed: _busy ? null : _activate,
              child: Text(context.t(LibraryCommon.activateHosted)),
            ),
            TextButton(
              key: const ValueKey('other-hosted-email'),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _sent = false;
                      _error = null;
                    }),
              child: Text(context.t(LibraryCommon.otherEmail)),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: Space.md),
            Text(
              context.t(_error!),
              key: const ValueKey('hosted-error'),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: DutivaTokens.of(context).neg),
            ),
          ],
        ],
      );
    },
  );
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
