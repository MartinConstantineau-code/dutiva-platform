// The candidate's applications (ADR-0026): newest first, each with its
// status in the words both sides use and its one colour. One opens to what
// was sent; it can be withdrawn while it is not closed (the core's rule),
// after a question, since a withdrawal cannot be undone.

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'board.dart';
import 'brand.dart';
import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class ApplicationsScreen extends StatelessWidget {
  const ApplicationsScreen({super.key, required this.workspace, this.onBrowse});
  final Workspace workspace;

  /// Goes to the board (the shell's first tab).
  final VoidCallback? onBrowse;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final apps = workspace.applications;
      return CareersPage(
        title: context.t(CareersBoard.yourApplications),
        children: [
          if (apps.isEmpty)
            CareersCard(
              title: context.t(CareersBoard.noApplications),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    key: const ValueKey('browse'),
                    onPressed: onBrowse,
                    child: Text(context.t(CareersBoard.browse)),
                  ),
                ),
              ],
            )
          else
            CareersCard(
              children: [
                for (final a in apps)
                  RecordTile(
                    key: ValueKey('application-${a.id}'),
                    title: a.postingTitle ?? context.t(CareersBoard.postingClosed),
                    subtitle: [
                      ?a.organizationName,
                      if (a.appliedAt.isNotEmpty)
                        '${context.t(CareersBoard.applied)} ${when(context, a.appliedAt)}',
                    ].join(' · '),
                    leading: StatusChip(a.status, CareersBoard.status(a.status)),
                    pending: a.pendingSync,
                    error: a.syncError,
                    onTap: () =>
                        open(context, ApplicationScreen(workspace: workspace, applicationId: a.id)),
                  ),
              ],
            ),
          if (apps.isNotEmpty) const CaughtUp(),
        ],
      );
    },
  );
}

class ApplicationScreen extends StatelessWidget {
  const ApplicationScreen({super.key, required this.workspace, required this.applicationId});
  final Workspace workspace;
  final String applicationId;

  Future<void> _withdraw(BuildContext context, CareersApplication a) async {
    final ok = await confirm(
      context,
      CareersBoard.withdraw,
      CareersBoard.withdrawAsk,
      CareersBoard.withdraw,
    );
    if (!ok || !context.mounted) return;
    if (await attempt(context, workspace, () => workspace.core.withdraw(a.id)) && context.mounted) {
      say(context, CareersBoard.withdrawn);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final a = workspace.applications.where((x) => x.id == applicationId).firstOrNull;
      if (a == null) {
        return CareersScreen(
          title: context.t(CareersCommon.applications),
          children: [Quiet(context.t(CareersRules.codes['not_found']!))],
        );
      }
      return CareersScreen(
        title: a.postingTitle ?? context.t(CareersBoard.postingClosed),
        children: [
          Row(
            children: [
              StatusChip(a.status, CareersBoard.status(a.status)),
              const SizedBox(width: 8),
              Expanded(child: Quiet(a.organizationName ?? '')),
            ],
          ),
          SyncLine(
            pending: a.pendingSync,
            error: a.syncError,
            useServerKey: ValueKey('application-${a.id}-use-server-row'),
            keepLocalKey: ValueKey('application-${a.id}-keep-local-row'),
            onUseServer: () async {
              await attempt(
                context,
                workspace,
                () => workspace.core.useServerRow('application', a.id),
              );
            },
            onKeepLocal: () async {
              await attempt(
                context,
                workspace,
                () => workspace.core.keepLocalRow('application', a.id),
              );
            },
          ),
          const SizedBox(height: 16),
          if (a.postingTitle != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('view-posting'),
                onPressed: () =>
                    open(context, PostingScreen(workspace: workspace, postingId: a.postingId)),
                child: Text(context.t(CareersBoard.viewPosting)),
              ),
            ),
          if (a.coverLetter case final l?)
            CareersCard(title: context.t(CareersBoard.coverLetter), children: [CopyableText(l)]),
          CareersCard(
            title: context.t(CareersBoard.sentResume),
            children: [CopyableText(a.resume)],
          ),
          if (a.mayWithdraw)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const ValueKey('withdraw'),
                onPressed: () => _withdraw(context, a),
                child: Text(context.t(CareersBoard.withdraw)),
              ),
            ),
        ],
      );
    },
  );
}
