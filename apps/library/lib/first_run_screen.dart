// The first-run choice on a replacement device. Restore happens before the
// vault is first opened; after this screen finishes, the ordinary boot opens
// the restored encrypted copy as its only evidence that restoration worked.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'first_run.dart';
import 'portable.dart';
import 'ui.dart';

class FirstRunScreen extends StatefulWidget {
  const FirstRunScreen({super.key, required this.restore, required this.finish, this.portable});

  final LibraryFirstRunRestore restore;
  final VoidCallback finish;

  /// Process-local portable setup; the endpoint is written before the first
  /// vault boot chooses its remote profile.
  final PortablePairing? portable;

  @override
  State<FirstRunScreen> createState() => _FirstRunScreenState();
}

class _FirstRunScreenState extends State<FirstRunScreen> {
  final _errorKey = GlobalKey();
  final _recovery = TextEditingController();
  final _url = TextEditingController();
  final _bucket = TextEditingController();
  final _prefix = TextEditingController();
  final _region = TextEditingController();
  final _keyId = TextEditingController();
  final _secret = TextEditingController();
  final _portableEndpoint = TextEditingController();
  final _pairingSecret = TextEditingController();
  final _deviceLabel = TextEditingController();
  bool _restoring = false;
  bool _restoreChosen = false;
  bool _portableChosen = false;
  bool _seeded = false;
  bool _busy = false;
  Msg? _error;
  List<BackupInfo>? _backups;
  BackupInfo? _selected;
  int _done = 0;
  int _total = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_seeded) {
      _portableEndpoint.text = widget.portable?.endpoint ?? '';
      _pairingSecret.text = widget.portable?.pairingSecret ?? '';
      _deviceLabel.text = widget.portable?.deviceLabel ?? context.t(LibraryCommon.thisDevice);
      _seeded = true;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _recovery,
      _url,
      _bucket,
      _prefix,
      _region,
      _keyId,
      _secret,
      _portableEndpoint,
      _pairingSecret,
      _deviceLabel,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  BackupAccess get _access => BackupAccess(
    url: _url.text,
    bucket: _bucket.text,
    prefix: _prefix.text,
    region: _region.text,
    keyId: _keyId.text,
    secret: _secret.text,
  );

  bool get _portableReady =>
      _portableEndpoint.text.trim().isNotEmpty &&
      _pairingSecret.text.trim().isNotEmpty &&
      _deviceLabel.text.trim().isNotEmpty;

  Future<void> _startPortable() async {
    final portable = widget.portable;
    if (portable == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await portable.begin(_portableEndpoint.text, _pairingSecret.text, _deviceLabel.text);
      widget.finish();
    } on Failure catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error.kind == FailureKind.rejected && error.code == 'bad_endpoint'
            ? LibraryCommon.portableEndpointInvalid
            : LibraryCommon.portableSetupIncomplete,
      );
    } on Object catch (_) {
      if (mounted) setState(() => _error = LibraryCommon.portableSetupIncomplete);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _accessReady =>
      _recovery.text.trim().isNotEmpty &&
      _url.text.trim().isNotEmpty &&
      _bucket.text.trim().isNotEmpty &&
      _keyId.text.trim().isNotEmpty &&
      _secret.text.isNotEmpty;

  void _fail(Msg error) {
    if (!mounted) return;
    setState(() => _error = error);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final errorContext = _errorKey.currentContext;
      if (mounted && errorContext != null) {
        Scrollable.ensureVisible(
          errorContext,
          duration: MediaQuery.disableAnimationsOf(errorContext)
              ? Duration.zero
              : const Duration(milliseconds: 250),
          alignment: 0.2,
        );
      }
    });
  }

  Future<void> _find() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _backups = null;
      _selected = null;
    });
    try {
      final backups = await widget.restore.backups(_recovery.text, _access);
      if (!mounted) return;
      setState(() => _backups = backups);
    } on Object catch (e) {
      _fail(backupFailureWords(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final selected = _selected;
    if (selected == null || _busy) return;
    setState(() {
      _busy = true;
      _restoring = true;
      _error = null;
      _done = 0;
      _total = 0;
    });
    try {
      await widget.restore.restore(_recovery.text, _access, selected.id, (done, total) {
        if (mounted) {
          setState(() {
            _done = done;
            _total = total;
          });
        }
      });
      widget.finish();
    } on Object catch (e) {
      if (mounted) setState(() => _restoring = false);
      _fail(backupFailureWords(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration label(Msg m) => InputDecoration(labelText: context.t(m));
    final children = <Widget>[
      Quiet(
        context.t(
          _portableChosen
              ? LibraryCommon.portableIntro
              : _restoreChosen
              ? LibraryCommon.restoreAccessBody
              : LibraryCommon.firstRunBody,
        ),
      ),
      const SizedBox(height: Space.lg),
      if (!_restoreChosen) ...[
        FilledButton.icon(
          key: const ValueKey('first-start-empty'),
          onPressed: widget.finish,
          icon: const Icon(LucideIcons.sparkles),
          label: Text(context.t(LibraryCommon.startEmpty)),
        ),
        const SizedBox(height: Space.md),
        OutlinedButton.icon(
          key: const ValueKey('first-restore'),
          onPressed: () => setState(() => _restoreChosen = true),
          icon: const Icon(LucideIcons.archiveRestore),
          label: Text(context.t(LibraryCommon.restoreBackup)),
        ),
        if (widget.portable != null) ...[
          const SizedBox(height: Space.md),
          OutlinedButton.icon(
            key: const ValueKey('first-portable'),
            onPressed: () => setState(() {
              _portableChosen = true;
              _restoreChosen = true;
            }),
            icon: const Icon(LucideIcons.link),
            label: Text(context.t(LibraryCommon.portableFirstRun)),
          ),
        ],
      ] else if (_portableChosen) ...[
        TextField(
          key: const ValueKey('first-portable-endpoint'),
          controller: _portableEndpoint,
          decoration: InputDecoration(
            labelText: context.t(LibraryCommon.portableEndpoint),
            helperText: context.t(LibraryCommon.portableEndpointHint),
          ),
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-pairing-code'),
          controller: _pairingSecret,
          decoration: InputDecoration(
            labelText: context.t(LibraryCommon.pairingCode),
            helperText: context.t(LibraryCommon.pairingCodeHint),
          ),
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-device-label'),
          controller: _deviceLabel,
          decoration: InputDecoration(
            labelText: context.t(LibraryCommon.deviceName),
            helperText: context.t(LibraryCommon.deviceNameHint),
          ),
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.lg),
        FilledButton.icon(
          key: const ValueKey('first-pair-portable'),
          onPressed: _portableReady && !_busy ? _startPortable : null,
          icon: const Icon(LucideIcons.link),
          label: Text(context.t(LibraryCommon.pairDevice)),
        ),
      ] else ...[
        TextField(
          key: const ValueKey('first-recovery-code'),
          controller: _recovery,
          minLines: 2,
          maxLines: 4,
          autocorrect: false,
          enableSuggestions: false,
          decoration: label(LibraryCommon.recoveryCode),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-own-url'),
          controller: _url,
          decoration: label(LibraryCommon.ownUrl),
          keyboardType: TextInputType.url,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-own-bucket'),
          controller: _bucket,
          decoration: label(LibraryCommon.ownBucket),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-own-prefix'),
          controller: _prefix,
          decoration: label(LibraryCommon.ownPrefix),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-own-region'),
          controller: _region,
          decoration: label(LibraryCommon.ownRegion),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-own-key-id'),
          controller: _keyId,
          decoration: label(LibraryCommon.ownKeyId),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('first-own-secret'),
          controller: _secret,
          decoration: label(LibraryCommon.ownSecret),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.lg),
        if (!_restoring)
          FilledButton.icon(
            key: const ValueKey('first-find-backups'),
            onPressed: _accessReady && !_busy ? _find : null,
            icon: const Icon(LucideIcons.search),
            label: Text(context.t(LibraryCommon.findBackups)),
          ),
        if (_backups != null && !_restoring) ...[
          const SizedBox(height: Space.lg),
          if (_backups!.isEmpty)
            Quiet(context.t(LibraryCommon.noBackups))
          else ...[
            RadioGroup<BackupInfo>(
              groupValue: _selected,
              onChanged: (v) => setState(() => _selected = v),
              child: Column(
                children: [
                  for (final backup in _backups!)
                    RadioListTile<BackupInfo>.adaptive(
                      key: ValueKey('backup-${backup.id}'),
                      value: backup,
                      title: Text(formatBackupLine(context, backup)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.md),
            FilledButton.icon(
              key: const ValueKey('first-restore-selected'),
              onPressed: _selected == null || _busy ? null : _restore,
              icon: const Icon(LucideIcons.archiveRestore),
              label: Text(context.t(LibraryCommon.restoreSelected)),
            ),
          ],
        ],
        if (_restoring) ...[
          const SizedBox(height: Space.lg),
          LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
          const SizedBox(height: Space.sm),
          Quiet(context.tf(LibraryCommon.restoringBackup, {'done': '$_done', 'total': '$_total'})),
        ],
      ],
      if (_error case final error?) ...[
        const SizedBox(height: Space.lg),
        SizedBox(
          key: _errorKey,
          width: double.infinity,
          child: Text(
            context.t(error),
            key: const ValueKey('first-run-error'),
            style: TextStyle(color: DutivaTokens.of(context).status('broken')),
          ),
        ),
      ],
    ];
    return LibraryPage(
      title: context.t(LibraryCommon.firstRunTitle),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          sliver: SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ],
    );
  }
}
