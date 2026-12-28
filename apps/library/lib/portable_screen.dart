// Portable encrypted sync pairing: the person points a fresh library at an
// endpoint they control, pastes a one-time DLP1 pairing code, and finishes the
// credential-bound encrypted device registration. The core owns validation,
// exact retry and registration ciphertext; this screen only collects input.

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'hosted_devices.dart';
import 'key.dart';
import 'portable.dart';
import 'ui.dart';
import 'workspace.dart';

class PortableScreen extends StatefulWidget {
  const PortableScreen({super.key, required this.workspace, required this.portable});

  final Workspace workspace;
  final PortablePairing portable;

  @override
  State<PortableScreen> createState() => _PortableScreenState();
}

class _PortableScreenState extends State<PortableScreen> {
  final _secret = TextEditingController();
  final _label = TextEditingController();
  final _endpoint = TextEditingController();
  var _seeded = false;
  var _correctingEndpoint = false;
  var _busy = false;
  var _devicesVersion = 0;
  Msg? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seeded) {
      _secret.text = widget.portable.pairingSecret ?? '';
      _label.text =
          widget.workspace.hostedRegistration?.label ??
          widget.portable.deviceLabel ??
          context.t(LibraryCommon.thisDevice);
      _seeded = true;
    }
  }

  @override
  void dispose() {
    _secret.dispose();
    _label.dispose();
    _endpoint.dispose();
    super.dispose();
  }

  Msg _failure(Object error) => switch (error) {
    Failure(
      kind: FailureKind.rejected,
      code: 'invalid_pairing' ||
          'pairing_not_found' ||
          'pairing_expired' ||
          'pairing_consumed' ||
          'different_account',
    ) =>
      LibraryCommon.portablePairingRefused,
    Failure(kind: FailureKind.rejected, code: 'bad_endpoint') =>
      LibraryCommon.portableEndpointInvalid,
    Failure(kind: FailureKind.rejected, code: 'incompatible_devices') =>
      LibraryCommon.portableIncompatible,
    Failure(kind: FailureKind.rejected, code: 'rate_limited') => LibraryCommon.tooMany,
    Failure(kind: FailureKind.signedOut) => LibraryCommon.portableAccessEnded,
    _ => failureWords(error),
  };

  Future<void> _useCorrectedEndpoint() async {
    if (_busy) return;
    final input = _endpoint.text.trim();
    if (input == widget.portable.endpoint) {
      setState(() => _correctingEndpoint = false);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final canonical = await widget.workspace.replaceUnpairedPortableEndpoint(input);
      await widget.portable.noteCorrectedEndpoint(canonical);
      if (mounted) {
        setState(() {
          _endpoint.text = canonical;
          _correctingEndpoint = false;
        });
        Feel.commit();
      }
    } on Object catch (error) {
      widget.portable.noteFailed(error);
      if (mounted) setState(() => _error = _failure(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pair() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final paired = widget.workspace.hostedEmail != null;
      widget.portable.edit(pairingSecret: paired ? null : _secret.text, deviceLabel: _label.text);
      if (paired) {
        await widget.workspace.finishPortableRegistration(_label.text.trim());
        widget.portable.noteComplete();
      } else {
        await widget.workspace.pairPortable(_secret.text.trim());
        widget.portable.notePaired();
      }
      if (mounted) Feel.commit();
    } on Object catch (error) {
      if (widget.workspace.hostedEmail != null) widget.portable.notePaired();
      widget.portable.noteFailed(error);
      if (mounted) setState(() => _error = _failure(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// An uncertain pairing claim must be retried byte-for-byte. Terminal
  /// refusals retire that durable claim, so only they unlock correction.
  bool get _pairingSecretLocked {
    if (widget.portable.pairingSecret == null) return false;
    return switch (widget.portable.lastError) {
      Failure(
        kind: FailureKind.rejected,
        code: 'invalid_pairing' ||
            'pairing_not_found' ||
            'pairing_expired' ||
            'pairing_consumed' ||
            'different_account',
      ) =>
        false,
      _ => true,
    };
  }

  Future<void> _sync() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pass = await widget.workspace.hostedSyncNow();
      if (mounted) {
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
    } on Object catch (error) {
      if (mounted) setState(() => _error = _failure(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  InputDecoration _decoration(Msg label, [Msg? hint]) => InputDecoration(
    labelText: context.t(label),
    helperText: hint == null ? null : context.t(hint),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.workspace, widget.portable]),
    builder: (context, _) {
      final workspace = widget.workspace;
      final active = workspace.hostedActive;
      final paired = workspace.hostedEmail != null;
      final portableError = widget.portable.lastError;
      final shownError = _error ?? (portableError == null ? null : _failure(portableError));
      return LibraryScreen(
        title: context.t(LibraryCommon.portableSync),
        children: [
          Quiet(context.t(LibraryCommon.portableIntro)),
          const SizedBox(height: Space.sm),
          Quiet(context.t(LibraryCommon.portableRenewal)),
          const SizedBox(height: Space.lg),
          ListTile(
            key: const ValueKey('portable-endpoint-line'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.server),
            title: Text(context.t(LibraryCommon.portableEndpoint)),
            subtitle: CopyableText(widget.portable.endpoint),
          ),
          if (!active && !paired) ...[
            if (workspace.hostedRegistration != null) ...[
              Quiet(context.t(LibraryCommon.portableRecoveryBody)),
              const SizedBox(height: Space.sm),
            ],
            if (workspace.hostedRegistration == null) ...[
              if (!_correctingEndpoint)
                TextButton.icon(
                  key: const ValueKey('portable-correct-endpoint'),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _endpoint.text = widget.portable.endpoint;
                          _correctingEndpoint = true;
                          _error = null;
                        }),
                  icon: const Icon(LucideIcons.pencil),
                  label: Text(context.t(LibraryCommon.portableChangeEndpoint)),
                )
              else ...[
                const SizedBox(height: Space.sm),
                Quiet(context.t(LibraryCommon.portableEndpointChangeBody)),
                const SizedBox(height: Space.sm),
                TextField(
                  key: const ValueKey('portable-endpoint-input'),
                  controller: _endpoint,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: _decoration(
                    LibraryCommon.portableEndpoint,
                    LibraryCommon.portableEndpointHint,
                  ),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: Space.sm),
                OutlinedButton.icon(
                  key: const ValueKey('portable-use-endpoint'),
                  onPressed: _busy ? null : _useCorrectedEndpoint,
                  icon: const Icon(LucideIcons.check),
                  label: Text(context.t(LibraryCommon.portableUseEndpoint)),
                ),
              ],
            ],
          ],
          if (active && workspace.hostedRegistration != null) ...[
            const SizedBox(height: Space.md),
            ListTile(
              key: const ValueKey('portable-active'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                LucideIcons.circleCheck,
                color: DutivaTokens.of(context).status('good'),
              ),
              title: Text(context.t(LibraryCommon.portableOn)),
              subtitle: Text(
                context.tf(LibraryCommon.hostedDeviceLine, {
                  'label': workspace.hostedRegistration!.label,
                }),
              ),
            ),
            const SizedBox(height: Space.md),
            FilledButton.icon(
              key: const ValueKey('portable-sync-now'),
              onPressed: _busy ? null : _sync,
              icon: const Icon(LucideIcons.refreshCw),
              label: Text(context.t(LibraryCommon.ownSyncNow)),
            ),
            const SizedBox(height: Space.xl),
            HostedDeviceSection(
              workspace: workspace,
              currentDeviceId: workspace.hostedRegistration!.id,
              reloadToken: _devicesVersion,
            ),
          ] else ...[
            if (paired) ...[
              const SizedBox(height: Space.lg),
              ListTile(
                key: const ValueKey('portable-pending'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  LucideIcons.triangleAlert,
                  color: DutivaTokens.of(context).status('partial'),
                ),
                title: Text(context.t(LibraryCommon.portablePending)),
                subtitle: Text(context.t(LibraryCommon.portablePendingBody)),
              ),
              const SizedBox(height: Space.sm),
              Quiet(context.t(LibraryCommon.portableKeyFirst)),
              const SizedBox(height: Space.sm),
              OutlinedButton.icon(
                key: const ValueKey('portable-key-first'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => LibraryKeyScreen(workspace: workspace)),
                ),
                icon: const Icon(LucideIcons.keyRound),
                label: Text(context.t(LibraryCommon.useLibraryKeyFirst)),
              ),
            ] else ...[
              const SizedBox(height: Space.lg),
              TextField(
                key: const ValueKey('portable-pairing-code'),
                controller: _secret,
                enabled: !_pairingSecretLocked,
                autocorrect: false,
                enableSuggestions: false,
                decoration: _decoration(LibraryCommon.pairingCode, LibraryCommon.pairingCodeHint),
                textInputAction: TextInputAction.next,
              ),
            ],
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('portable-device-label'),
              controller: _label,
              enabled: workspace.hostedRegistration == null,
              textCapitalization: TextCapitalization.words,
              decoration: _decoration(LibraryCommon.deviceName, LibraryCommon.deviceNameHint),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _pair(),
            ),
            const SizedBox(height: Space.lg),
            FilledButton.icon(
              key: const ValueKey('portable-pair'),
              onPressed: _busy ? null : _pair,
              icon: const Icon(LucideIcons.link),
              label: Text(
                context.t(paired ? LibraryCommon.finishPortableSetup : LibraryCommon.pairDevice),
              ),
            ),
          ],
          if (shownError != null) ...[
            const SizedBox(height: Space.md),
            Semantics(
              liveRegion: true,
              child: Text(
                context.t(shownError),
                key: const ValueKey('portable-error'),
                style: TextStyle(color: DutivaTokens.of(context).neg),
              ),
            ),
          ],
        ],
      );
    },
  );
}
