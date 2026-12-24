// Home (ADR-0023; the specs' ARCHITECTURE.md): the operating picture as
// the core's `ops_home` gives it, from stored rows and within the member's
// reach: what of theirs is due today and late, approvals waiting on their
// decision, open opportunities, what changed lately, filings coming due,
// and notifications. Before the first record, it leads the setup path;
// it never shows a made-up number. Helm's proposals wait here for a
// person's confirm, and his summary words the server's own counts.
// Settings open from its corner, Helm from the top, as on every page.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
import 'governance.dart';
import 'helm.dart';
import 'records.dart';
import 'relationships.dart';
import 'settings.dart';
import 'ui.dart';
import 'work.dart';
import 'workspace.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.workspace, required this.prefs, this.now});
  final Workspace workspace;
  final Prefs prefs;

  /// Now, for a test; the device's clock otherwise.
  final DateTime? now;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  OpsHome? _home;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final home = await widget.workspace.core.home(rfc3339(widget.now ?? DateTime.now()));
      if (mounted) setState(() => _home = home);
    } on Failure {
      // The last picture stays.
    }
  }

  Future<void> _read1(OpsNotification n) async {
    final w = widget.workspace;
    if (n.readAt != null) return;
    if (await attempt(context, () => w.core.markNotificationRead(n.id))) await w.changed();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final h = _home;
    final access = AccessScope.of(context);
    final fr = context.isFrench;
    Widget count(String key, Msg label, int n) => Expanded(
      child: Semantics(
        container: true,
        child: Column(
          key: ValueKey(key),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$n',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Quiet(context.t(label)),
          ],
        ),
      ),
    );
    Widget taskTile(OpsTask t) => RecordTile(
      key: ValueKey('home-task-${t.id}'),
      title: t.title,
      subtitle: taskLine(context, w, t),
      pending: t.pendingSync,
      error: t.syncError,
      workspace: w,
      kind: 'task',
      id: t.id,
      onTap: () => open(context, TaskForm(workspace: w, task: t)),
    );
    final unread = [
      for (final n in w.notifications)
        if (n.readAt == null) n,
    ];
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => OpsPage(
        title: w.active?.name ?? context.t(OpsCommon.home),
        actions: [
          HelmButton(workspace: w),
          IconButton(
            key: const ValueKey('open-settings'),
            tooltip: context.t(OpsCommon.settings),
            icon: const Icon(LucideIcons.settings),
            onPressed: () => open(context, SettingsScreen(workspace: w, prefs: widget.prefs)),
          ),
        ],
        children: [
          Quiet(context.t(OpsHomeText.intro)),
          const SizedBox(height: Space.md),
          if (w.notice != null) ...[Quiet(context.t(w.notice!)), const SizedBox(height: Space.sm)],
          if (w.isEmpty)
            OpsCard(
              key: const ValueKey('empty-home'),
              title: context.t(OpsHomeText.emptyTitle),
              children: [
                Text(context.t(OpsHomeText.emptyBody)),
                const SizedBox(height: Space.md),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    if (w.writesKind('company'))
                      FilledButton.tonal(
                        key: const ValueKey('setup-company'),
                        onPressed: () => open(context, CompanyForm(workspace: w)),
                        child: Text(context.t(OpsHomeText.firstCompany)),
                      ),
                    if (w.writesKind('plan'))
                      FilledButton.tonal(
                        key: const ValueKey('setup-plan'),
                        onPressed: () => open(context, PlanForm(workspace: w)),
                        child: Text(context.t(OpsHomeText.firstPlan)),
                      ),
                    if (w.active?.manages ?? false)
                      OutlinedButton(
                        key: const ValueKey('setup-team'),
                        onPressed: () =>
                            open(context, SettingsScreen(workspace: w, prefs: widget.prefs)),
                        child: Text(context.t(OpsHomeText.inviteTeam)),
                      ),
                  ],
                ),
              ],
            ),
          HelmInboxCard(workspace: w),
          // Helm on the device (ADR-0034): asked once the organization has
          // something in it (not in focus), then what it prepared.
          if (!w.isEmpty && !access.focusMode && w.agent?.chosen == false)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: AgentQuestion(host: w, look: helmLook(w)),
            ),
          if (w.proposals.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: AgentSuggestions(host: w, look: helmLook(w)),
            ),
          if (!w.isEmpty && !access.focusMode) HelmSummaryCard(workspace: w),
          if (h != null && !w.isEmpty && !access.hideCounts && !access.focusMode)
            OpsCard(
              children: [
                Row(
                  children: [
                    count('count-due', OpsHomeText.countDue, h.tasksDueToday.length),
                    count('count-late', OpsHomeText.countLate, h.tasksOverdue.length),
                  ],
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    count('count-approvals', OpsHomeText.countApprovals, h.approvalsWaiting.length),
                    count('count-open', OpsHomeText.countOpen, h.openOpportunities.length),
                  ],
                ),
              ],
            ),
          if (h != null && w.reads('work')) ...[
            OpsCard(
              key: const ValueKey('home-due'),
              title: context.t(OpsHomeText.dueToday),
              children: [
                if (h.tasksDueToday.isEmpty && h.tasksOverdue.isEmpty)
                  Quiet(context.t(OpsHomeText.nothingDue)),
                for (final t in h.tasksDueToday) taskTile(t),
                if (h.tasksOverdue.isNotEmpty) ...[
                  const SizedBox(height: Space.sm),
                  Text(
                    context.t(OpsHomeText.overdue),
                    style: TextStyle(color: DutivaTokens.of(context).neg),
                  ),
                  for (final t in h.tasksOverdue) taskTile(t),
                ],
              ],
            ),
            OpsCard(
              key: const ValueKey('home-approvals'),
              title: context.t(OpsHomeText.approvals),
              children: [
                if (h.approvalsWaiting.isEmpty) Quiet(context.t(OpsHomeText.noApprovals)),
                for (final a in h.approvalsWaiting)
                  RecordTile(
                    key: ValueKey('home-approval-${a.id}'),
                    title: approvalTitle(context, w, a),
                    subtitle: context.tf(OpsApprovals.requestedBy, {
                      'who': memberWords(context, w, a.requestedByMemberId),
                    }),
                    onTap: () => open(context, ApprovalScreen(workspace: w, approval: a)),
                  ),
              ],
            ),
          ],
          if (h != null && w.reads('governance'))
            OpsCard(
              key: const ValueKey('home-filings'),
              title: context.t(OpsHomeText.filings),
              children: [
                if (h.upcomingFilings.isEmpty) Quiet(context.t(OpsHomeText.noFilings)),
                for (final f in h.upcomingFilings)
                  RecordTile(
                    key: ValueKey('home-filing-${f.id}'),
                    title: '${f.kind} · ${w.entityName(f.entityId) ?? ''}',
                    subtitle: filingLine(context, f),
                    onTap: () =>
                        open(context, FilingForm(workspace: w, entityId: f.entityId, filing: f)),
                  ),
              ],
            ),
          if (h != null && w.reads('relationships') && !access.focusMode)
            OpsCard(
              key: const ValueKey('home-opportunities'),
              title: context.t(OpsHomeText.opportunities),
              children: [
                if (h.openOpportunities.isEmpty) Quiet(context.t(OpsHomeText.noOpportunities)),
                for (final o in h.openOpportunities.take(5))
                  RecordTile(
                    key: ValueKey('home-opportunity-${o.id}'),
                    title: o.title,
                    subtitle: [
                      context.t(
                        OpsOpportunities.stages[o.stage] ?? OpsOpportunities.stages['lead']!,
                      ),
                      money(context, o.value, o.currency),
                    ].where((s) => s.isNotEmpty).join(' · '),
                    onTap: () => open(context, OpportunityForm(workspace: w, opportunity: o)),
                  ),
              ],
            ),
          if (h != null && w.reads('records') && !access.focusMode)
            OpsCard(
              key: const ValueKey('home-recent'),
              title: context.t(OpsHomeText.recent),
              children: [
                if (h.recentRecords.isEmpty) Quiet(context.t(OpsHomeText.noRecent)),
                for (final r in h.recentRecords)
                  RecordTile(
                    key: ValueKey('home-recent-${r.id}'),
                    title: r.title,
                    subtitle: [
                      context.t(
                        OpsHomeText.recentKinds[r.kind] ?? OpsHomeText.recentKinds['document']!,
                      ),
                      if (r.at.isNotEmpty) formatWhen(r.at, french: fr),
                    ].join(' · '),
                    onTap: () {
                      final page = r.kind == 'knowledge'
                          ? w.knowledge
                                .where((k) => k.id == r.id)
                                .map<Widget>((k) => KnowledgeForm(workspace: w, entry: k))
                                .firstOrNull
                          : w.documents
                                .where((d) => d.id == r.id)
                                .map<Widget>((d) => DocumentForm(workspace: w, document: d))
                                .firstOrNull;
                      if (page != null) open(context, page);
                    },
                  ),
              ],
            ),
          OpsCard(
            key: const ValueKey('home-notifications'),
            title: context.t(OpsHomeText.notifications),
            trailing: unread.isEmpty || access.hideCounts
                ? null
                : Text(
                    unread.length == 1
                        ? context.t(OpsHomeText.unreadOne)
                        : context.tf(OpsHomeText.unread, {'n': '${unread.length}'}),
                    key: const ValueKey('unread'),
                  ),
            children: [
              if (w.notifications.isEmpty) Quiet(context.t(OpsHomeText.noNotifications)),
              for (final n in w.notifications.take(10))
                ListTile(
                  key: ValueKey('notification-${n.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    n.readAt == null ? LucideIcons.bellDot : LucideIcons.bell,
                    color: n.readAt == null ? DutivaTokens.of(context).signal : null,
                  ),
                  title: Text(inLang(context, n.titleEn, n.titleFr)),
                  subtitle: Text(
                    [
                      inLang(context, n.bodyEn, n.bodyFr),
                      if (n.createdAt != null) formatWhen(n.createdAt!, french: fr),
                    ].where((s) => s.isNotEmpty).join('\n'),
                  ),
                  trailing: n.readAt == null
                      ? TextButton(
                          key: ValueKey('read-${n.id}'),
                          onPressed: () => _read1(n),
                          child: Text(context.t(OpsHomeText.markRead)),
                        )
                      : null,
                ),
            ],
          ),
          Quiet(context.t(OpsCommon.recordsNote)),
        ],
      ),
    );
  }
}
