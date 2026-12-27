// Object-only encrypted backup: publication is exact and resumable in the
// core; this screen only starts it, shows durable progress and lists what is
// complete. Restore belongs to first-run setup, before any vault is open.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'own.dart';
import 'ui.dart';
import 'workspace.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final _errorKey = GlobalKey();
  List<BackupInfo>? _backups;
  Msg? _error;
  bool _loading = false;
  bool _loadQueued = false;

  Workspace get workspace => widget.workspace;

  void _fail(Msg error) {
    if (!mounted) return;
    setState(() => _error = error);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final errorContext = _errorKey.currentContext;
      if (mounted && errorContext != null) {
        Scrollable.ensureVisible(
          errorContext,
          duration: const Duration(milliseconds: 250),
          alignment: 0.2,
        );
      }
    });
  }

  void _loadWhenReady() {
    if (workspace.own == null || _backups != null || _loading || _loadQueued || _error != null) {
      return;
    }
    _loadQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadQueued = false;
      if (mounted) _load();
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (workspace.own == null || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      try {
        await workspace.backupSweep();
      } on Object {
        // Expired-garbage cleanup is maintenance. Its failure must not hide
        // complete backups that are still readable; it is retried here later.
      }
      final backups = await workspace.backupList();
      if (mounted) setState(() => _backups = backups);
    } on Object catch (e) {
      _fail(backupFailureWords(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _backup() async {
    try {
      await workspace.backupNow();
      await _load();
      if (mounted) say(context, context.t(LibraryCommon.backupDone));
    } on Object catch (e) {
      _fail(backupFailureWords(e));
    }
  }

  Future<void> _cancel() async {
    final yes = await confirm(
      context,
      title: context.t(LibraryCommon.backupCancel),
      body: context.t(LibraryCommon.backupCancelBody),
      yes: context.t(LibraryCommon.backupCancel),
      destructive: true,
    );
    if (!yes) return;
    try {
      await workspace.backupCancel();
    } on Object catch (e) {
      _fail(backupFailureWords(e));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      _loadWhenReady();
      final job = workspace.backupJob;
      final total = workspace.backupTotalParts;
      final progress = job == null || total == 0 ? null : job.uploadedParts / total;
      return LibraryScreen(
        title: context.t(LibraryCommon.backup),
        children: [
          Quiet(context.t(LibraryCommon.backupBody)),
          const SizedBox(height: Space.lg),
          if (_error case final error?) ...[
            SizedBox(
              key: _errorKey,
              width: double.infinity,
              child: Text(
                context.t(error),
                key: const ValueKey('backup-error'),
                style: TextStyle(color: DutivaTokens.of(context).status('broken')),
              ),
            ),
          ],
          if (workspace.own == null) ...[
            Quiet(context.t(LibraryCommon.backupNeedsOwn)),
            const SizedBox(height: Space.md),
            FilledButton.icon(
              key: const ValueKey('backup-set-up-own'),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => OwnScreen(workspace: workspace))),
              icon: const Icon(LucideIcons.server),
              label: Text(context.t(LibraryCommon.ownStorage)),
            ),
          ] else ...[
            if (job != null) ...[
              LinearProgressIndicator(key: const ValueKey('backup-progress'), value: progress),
              const SizedBox(height: Space.sm),
              Quiet(
                context.tf(LibraryCommon.backupProgress, {
                  'done': '${job.uploadedParts}',
                  'total': '$total',
                }),
              ),
              const SizedBox(height: Space.md),
            ],
            Wrap(
              spacing: Space.md,
              runSpacing: Space.md,
              children: [
                FilledButton.icon(
                  key: const ValueKey('backup-now'),
                  onPressed: workspace.backupRunning ? null : _backup,
                  icon: const Icon(LucideIcons.archive),
                  label: Text(
                    context.t(job == null ? LibraryCommon.backupNow : LibraryCommon.backupResume),
                  ),
                ),
                if (job != null)
                  OutlinedButton.icon(
                    key: const ValueKey('backup-cancel'),
                    onPressed: workspace.backupRunning ? null : _cancel,
                    icon: const Icon(LucideIcons.x),
                    label: Text(context.t(LibraryCommon.backupCancel)),
                  ),
              ],
            ),
            const SizedBox(height: Space.xl),
            if (_loading) const Center(child: CircularProgressIndicator.adaptive()),
            if (!_loading && _backups != null) ...[
              if (_backups!.isEmpty)
                Quiet(context.t(LibraryCommon.backupNone))
              else
                for (final backup in _backups!)
                  ListTile(
                    key: ValueKey('backup-${backup.id}'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.archive),
                    title: Text(formatBackupLine(context, backup)),
                  ),
            ],
          ],
        ],
      );
    },
  );
}
