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
import 'hosted_devices.dart';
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
  var _devicesVersion = 0;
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
      setState(() => _devicesVersion += 1);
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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final email = w.hostedEmail;
      final registration = w.hostedRegistration;
      final active = w.hostedActive;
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
            HostedDeviceSection(
              workspace: w,
              currentDeviceId: registration.id,
              reloadToken: _devicesVersion,
            ),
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
