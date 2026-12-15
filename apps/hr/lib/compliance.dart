// Tasks, policies, compliance and notifications (ADR-0020). Lists read the
// device's copy; forms save through the core, whose rules refuse what is
// wrong by code; the score is the core's (HR's part of formula v5), shown
// as a working signal, never a certification.

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'records.dart' show ChoiceField, DateField, SyncLine;
import 'screens.dart';
import 'sections.dart';
import 'sign_in.dart' show FormError;
import 'workspace.dart';

const _categories = [
  'general',
  'document',
  'onboarding',
  'policy',
  'law_update',
  'renewal',
  'signature',
  'review',
];
const _priorities = ['low', 'medium', 'high', 'critical'];
const _severities = ['info', 'low', 'medium', 'high', 'critical'];

Msg categoryName(String? c) => switch (c) {
  'document' => HrCompliance.catDocument,
  'onboarding' => HrCompliance.catOnboarding,
  'policy' => HrCompliance.catPolicy,
  'law_update' => HrCompliance.catLawUpdate,
  'renewal' => HrCompliance.catRenewal,
  'signature' => HrCompliance.catSignature,
  'review' => HrCompliance.catReview,
  _ => HrCompliance.catGeneral,
};

Msg levelName(String? p) => switch (p) {
  'info' => HrCompliance.info,
  'low' => HrCompliance.low,
  'high' => HrCompliance.high,
  'critical' => HrCompliance.critical,
  _ => HrCompliance.medium,
};

Msg taskStatusName(String? s) => switch (s) {
  'in_progress' => HrCompliance.statusInProgress,
  'blocked' => HrCompliance.statusBlocked,
  'completed' => HrCompliance.statusCompleted,
  'cancelled' => HrCompliance.statusCancelled,
  _ => HrCompliance.statusOpen,
};

Msg policyStatusName(String? s) => switch (s) {
  'needs_review' => HrCompliance.needsReview,
  'missing' => HrCompliance.missing,
  _ => HrCompliance.upToDate,
};

Msg findingStatusName(String? s) => switch (s) {
  'accepted' => HrCompliance.fAccepted,
  'in_progress' => HrCompliance.statusInProgress,
  'resolved' => HrCompliance.fResolved,
  'dismissed' => HrCompliance.fDismissed,
  _ => HrCompliance.statusOpen,
};

Msg obligationStatusName(String? s) => switch (s) {
  'ok' => HrCompliance.oOk,
  'in_progress' => HrCompliance.oInProgress,
  _ => HrCompliance.oNeedsEvidence,
};

/// Today as `YYYY-MM-DD`, in the device's time zone.
String today([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

bool _openTask(HrTask t) => t.status != 'completed' && t.status != 'cancelled';

/// Unfinished tasks due before today.
int overdueTasks(List<HrTask> tasks, String day) =>
    tasks.where((t) => _openTask(t) && t.dueDate != null && t.dueDate!.compareTo(day) < 0).length;

/// Unfinished tasks due in the next seven days, today included.
int tasksDueThisWeek(List<HrTask> tasks, DateTime now) {
  final from = today(now);
  final to = today(now.add(const Duration(days: 6)));
  return tasks
      .where(
        (t) =>
            _openTask(t) &&
            t.dueDate != null &&
            t.dueDate!.compareTo(from) >= 0 &&
            t.dueDate!.compareTo(to) <= 0,
      )
      .length;
}

/// A page that pushes over a tab: an app bar, a reading column.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.children, this.actions = const []});
  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => DutivaPage(
    title: title,
    actions: actions,
    padding: const EdgeInsets.all(Space.lg),
    children: children,
  );
}

Widget _gap() => const SizedBox(height: Space.md);

Widget _field(
  BuildContext context,
  Msg label,
  TextEditingController c, {
  Key? key,
  bool enabled = true,
  int lines = 1,
}) => Padding(
  padding: const EdgeInsets.only(bottom: Space.md),
  child: TextField(
    key: key,
    controller: c,
    enabled: enabled,
    minLines: lines,
    maxLines: lines == 1 ? 1 : lines + 4,
    decoration: InputDecoration(labelText: context.t(label)),
  ),
);

String? _text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

void _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

// ------------------------------------------------------------------- tasks

class TasksScreen extends StatelessWidget {
  const TasksScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      final day = today();
      return _Sheet(
        title: context.t(HrCompliance.tasks),
        children: [
          Semantics(
            header: true,
            child: Text(
              context.t(HrCompliance.tasksTitle),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          _gap(),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey('add-task'),
              onPressed: () => _push(context, TaskForm(workspace: workspace)),
              icon: const Icon(LucideIcons.listPlus),
              label: Text(context.t(HrCompliance.addTask)),
            ),
          ),
          _gap(),
          if (workspace.tasks.isEmpty)
            HrCard(children: [Quiet(context.t(HrCompliance.tasksEmpty))])
          else
            HrCard(
              children: [
                Builder(
                  builder: (context) {
                    Widget row(HrTask task) => CheckboxListTile.adaptive(
                      key: ValueKey('task-${task.id}'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: task.status == 'completed',
                      onChanged: task.status == 'cancelled'
                          ? null
                          : (done) async {
                              Feel.commit();
                              await workspace.saveTask(_with(task, done! ? 'completed' : 'open'));
                            },
                      title: Text(
                        task.title,
                        style: task.status == 'completed'
                            ? TextStyle(color: t.text3, decoration: TextDecoration.lineThrough)
                            : null,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              context.t(categoryName(task.category)),
                              context.t(levelName(task.priority)),
                              if (task.dueDate != null)
                                _openTask(task) && task.dueDate!.compareTo(day) < 0
                                    ? '${context.t(HrCompliance.overdue)} ${task.dueDate}'
                                    : '${context.t(HrCompliance.due)} ${task.dueDate}',
                            ].join(' · '),
                            style: TextStyle(color: t.text2),
                          ),
                          SyncLine(
                            pending: task.pendingSync,
                            error: task.syncError,
                            workspace: workspace,
                            kind: 'task',
                            id: task.id,
                          ),
                        ],
                      ),
                      secondary: IconButton(
                        tooltip: context.t(HrRecords.editPerson),
                        icon: const Icon(LucideIcons.pencil),
                        onPressed: () => _push(context, TaskForm(workspace: workspace, task: task)),
                      ),
                    );
                    final overdue = [
                      for (final task in workspace.tasks)
                        if (_openTask(task) &&
                            task.dueDate != null &&
                            task.dueDate!.compareTo(day) < 0)
                          task,
                    ];
                    final open = [
                      for (final task in workspace.tasks)
                        if (_openTask(task) && !overdue.contains(task)) task,
                    ];
                    final finished = [
                      for (final task in workspace.tasks)
                        if (!_openTask(task)) task,
                    ];
                    Widget capped(List<HrTask> tasks, String key) => CappedList(
                      count: tasks.length,
                      cap: 3,
                      toggleKey: key,
                      row: (i) => row(tasks[i]),
                      showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${tasks.length}'}),
                      showFewerLabel: context.t(HrCommon.showFewer),
                    );
                    Widget group(Msg title, List<HrTask> tasks, String key, {bool open = false}) =>
                        Disclosure(
                          title: context.t(title),
                          count: tasks.length,
                          toggleKey: key,
                          open: open,
                          child: capped(tasks, '$key-cap'),
                        );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (overdue.isNotEmpty)
                          group(HrCompliance.overdue, overdue, 'tasks-overdue', open: true),
                        if (open.isNotEmpty)
                          group(HrCommon.openNow, open, 'tasks-open', open: true),
                        if (finished.isNotEmpty)
                          group(HrCommon.finished, finished, 'tasks-finished'),
                      ],
                    );
                  },
                ),
              ],
            ),
        ],
      );
    },
  );
}

HrTask _with(HrTask t, String status) => HrTask(
  id: t.id,
  title: t.title,
  description: t.description,
  jurisdiction: t.jurisdiction,
  category: t.category,
  priority: t.priority,
  status: status,
  dueDate: t.dueDate,
  completedAt: t.completedAt,
  linkedKind: t.linkedKind,
  createdAt: t.createdAt,
  pendingSync: false,
);

class TaskForm extends StatefulWidget {
  const TaskForm({super.key, required this.workspace, this.task});
  final Workspace workspace;
  final HrTask? task;

  @override
  State<TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<TaskForm> {
  late final _title = TextEditingController(text: widget.task?.title);
  late final _details = TextEditingController(text: widget.task?.description);
  late String _category = widget.task?.category ?? 'general';
  late String _priority = widget.task?.priority ?? 'medium';
  late String _status = widget.task?.status ?? 'open';
  late String? _due = widget.task?.dueDate;
  Msg? _error;

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.task;
    try {
      await widget.workspace.saveTask(
        HrTask(
          id: e?.id ?? '',
          title: _title.text,
          description: _text(_details),
          jurisdiction: e?.jurisdiction,
          category: _category,
          priority: _priority,
          status: _status,
          dueDate: _due,
          completedAt: e?.completedAt,
          linkedKind: e?.linkedKind,
          createdAt: e?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    }
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    title: widget.task?.title ?? context.t(HrCompliance.addTask),
    children: [
      if (widget.task?.linkedKind != null) ...[Quiet(context.t(HrCompliance.madeBy)), _gap()],
      _field(context, HrCompliance.taskTitle, _title, key: const ValueKey('task-title')),
      _field(context, HrCompliance.description, _details, lines: 2),
      ChoiceField(
        label: HrCompliance.category,
        value: _category,
        options: _categories,
        name: categoryName,
        onChanged: (v) => setState(() => _category = v!),
      ),
      _gap(),
      ChoiceField(
        label: HrCompliance.priority,
        value: _priority,
        options: _priorities,
        name: levelName,
        onChanged: (v) => setState(() => _priority = v!),
      ),
      _gap(),
      ChoiceField(
        label: HrRecords.status,
        value: _status,
        options: const ['open', 'in_progress', 'blocked', 'completed', 'cancelled'],
        name: taskStatusName,
        onChanged: (v) => setState(() => _status = v!),
      ),
      _gap(),
      DateField(label: HrCompliance.due, value: _due, onChanged: (v) => setState(() => _due = v)),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.lg),
      FilledButton(
        key: const ValueKey('save-task'),
        onPressed: _save,
        child: Text(context.t(HrAccess.save)),
      ),
    ],
  );
}

// ---------------------------------------------------------------- policies

class PoliciesScreen extends StatelessWidget {
  const PoliciesScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      return _Sheet(
        title: context.t(HrCommon.policies),
        children: [
          Semantics(
            header: true,
            child: Text(
              context.t(HrCompliance.policiesTitle),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          _gap(),
          if (workspace.writes)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('add-policy'),
                onPressed: () => _push(context, PolicyForm(workspace: workspace)),
                icon: const Icon(LucideIcons.filePlus),
                label: Text(context.t(HrCompliance.addPolicy)),
              ),
            )
          else
            Quiet(context.t(HrAccess.readOnly)),
          _gap(),
          if (workspace.policies.isEmpty)
            HrCard(children: [Quiet(context.t(HrCompliance.policiesEmpty))])
          else
            HrCard(
              children: [
                Builder(
                  builder: (context) {
                    Widget row(HrPolicy p) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              context.t(policyStatusName(p.status)),
                              if (p.lastReviewed != null)
                                '${context.t(HrCompliance.lastReviewed)} ${p.lastReviewed}',
                            ].join(' · '),
                            style: TextStyle(color: p.status == 'up_to_date' ? t.text2 : t.warn),
                          ),
                          SyncLine(
                            pending: p.pendingSync,
                            error: p.syncError,
                            workspace: workspace,
                            kind: 'policy',
                            id: p.id,
                          ),
                        ],
                      ),
                      trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                      onTap: () => _push(context, PolicyForm(workspace: workspace, policy: p)),
                    );
                    final attention = [
                      for (final p in workspace.policies)
                        if (p.status != 'up_to_date') p,
                    ];
                    final current = [
                      for (final p in workspace.policies)
                        if (p.status == 'up_to_date') p,
                    ];
                    Widget capped(List<HrPolicy> policies, String key) => CappedList(
                      count: policies.length,
                      cap: 3,
                      toggleKey: key,
                      row: (i) => row(policies[i]),
                      showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${policies.length}'}),
                      showFewerLabel: context.t(HrCommon.showFewer),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (attention.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCommon.needsYou),
                            count: attention.length,
                            toggleKey: 'policies-attention',
                            open: true,
                            child: capped(attention, 'policies-attention-cap'),
                          ),
                        if (current.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCompliance.upToDate),
                            count: current.length,
                            toggleKey: 'policies-current',
                            child: capped(current, 'policies-current-cap'),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
        ],
      );
    },
  );
}

class PolicyForm extends StatefulWidget {
  const PolicyForm({super.key, required this.workspace, this.policy});
  final Workspace workspace;
  final HrPolicy? policy;

  @override
  State<PolicyForm> createState() => _PolicyFormState();
}

class _PolicyFormState extends State<PolicyForm> {
  late final _name = TextEditingController(text: widget.policy?.name);
  late String _status = widget.policy?.status ?? 'up_to_date';
  late String? _reviewed = widget.policy?.lastReviewed;
  Msg? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.policy;
    try {
      await widget.workspace.savePolicy(
        HrPolicy(
          id: e?.id ?? '',
          name: _name.text,
          status: _status,
          lastReviewed: _reviewed,
          createdAt: e?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final writes = widget.workspace.writes;
    return _Sheet(
      title: widget.policy?.name ?? context.t(HrCompliance.addPolicy),
      children: [
        if (!writes) ...[Quiet(context.t(HrAccess.readOnly)), _gap()],
        _field(
          context,
          HrCompliance.policyName,
          _name,
          key: const ValueKey('policy-name'),
          enabled: writes,
        ),
        ChoiceField(
          label: HrRecords.status,
          value: _status,
          options: const ['up_to_date', 'needs_review', 'missing'],
          name: policyStatusName,
          onChanged: (v) => setState(() => _status = v!),
          enabled: writes,
        ),
        _gap(),
        DateField(
          label: HrCompliance.lastReviewed,
          value: _reviewed,
          onChanged: (v) => setState(() => _reviewed = v),
          enabled: writes,
        ),
        if (_error != null) FormError(context.t(_error!)),
        if (writes) ...[
          const SizedBox(height: Space.lg),
          FilledButton(
            key: const ValueKey('save-policy'),
            onPressed: _save,
            child: Text(context.t(HrAccess.save)),
          ),
        ],
      ],
    );
  }
}

// -------------------------------------------------------------- compliance

/// The score as a figure, its note, and its parts.
class ScoreCard extends StatelessWidget {
  const ScoreCard({super.key, required this.score});
  final HrScore? score;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final s = score;
    final labels = {
      'policies': HrCompliance.compPolicies,
      'tasks': HrCompliance.compTasks,
      'findings': HrCompliance.compFindings,
      'obligations': HrCompliance.compObligations,
    };
    return HrCard(
      title: context.t(HrCompliance.score),
      children: [
        if (s?.score case final n?)
          Semantics(
            label: '${context.t(HrCompliance.score)}: $n / 100',
            child: Text(
              '$n',
              key: const ValueKey('score'),
              style: dataStyle(size: 40, color: t.text1),
            ),
          )
        else
          Quiet(context.t(HrCompliance.scoreNone)),
        if (s?.capped ?? false)
          Text(
            context.tf(HrCompliance.scoreCapped, {'ceiling': '69'}),
            style: TextStyle(color: t.neg),
          ),
        const SizedBox(height: Space.sm),
        for (final c in s?.components ?? const <HrScoreComponent>[])
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Row(
              children: [
                Expanded(child: Text(context.t(labels[c.key] ?? HrCompliance.compNone))),
                Text(
                  c.pct == null
                      ? context.t(HrCompliance.compNone)
                      : '${c.pct} % · ${c.done}/${c.total}',
                  style: dataStyle(color: t.text2),
                ),
              ],
            ),
          ),
        const SizedBox(height: Space.sm),
        Quiet(context.t(HrCompliance.scoreNote)),
      ],
    );
  }
}

class ComplianceScreen extends StatelessWidget {
  const ComplianceScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      final w = workspace;
      return _Sheet(
        title: context.t(HrCommon.compliance),
        children: [
          Semantics(
            header: true,
            child: Text(
              context.t(HrCompliance.complianceTitle),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          _gap(),
          ScoreCard(score: w.score),
          if (w.scoreHistory.isNotEmpty)
            Disclosure(
              title: context.t(HrCompliance.history),
              count: w.scoreHistory.length,
              toggleKey: 'score-history',
              child: HrCard(
                children: [
                  CappedList(
                    count: w.scoreHistory.length,
                    cap: 3,
                    toggleKey: 'score-history-cap',
                    row: (i) {
                      final m = w.scoreHistory[i];
                      return Row(
                        children: [
                          Expanded(child: Text(m.month.substring(0, 7))),
                          Text('${m.score}', style: dataStyle()),
                        ],
                      );
                    },
                    showAllLabel: () =>
                        context.tf(HrCommon.showAll, {'n': '${w.scoreHistory.length}'}),
                    showFewerLabel: context.t(HrCommon.showFewer),
                  ),
                ],
              ),
            ),
          HrCard(
            title: context.t(HrCompliance.findings),
            children: [
              if (w.findings.isEmpty) Quiet(context.t(HrCompliance.findingsEmpty)),
              if (w.findings.isNotEmpty)
                Builder(
                  builder: (context) {
                    Widget row(HrFinding f) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(f.title),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${context.t(levelName(f.severity))} · ${context.t(findingStatusName(f.status))}',
                            style: TextStyle(
                              color: f.severity == 'critical' && f.resolvedAt == null
                                  ? t.neg
                                  : t.text2,
                            ),
                          ),
                          SyncLine(
                            pending: f.pendingSync,
                            error: f.syncError,
                            workspace: w,
                            kind: 'finding',
                            id: f.id,
                          ),
                        ],
                      ),
                      onTap: () => _push(context, FindingForm(workspace: w, finding: f)),
                    );
                    bool closed(HrFinding f) =>
                        f.status == 'resolved' || f.status == 'dismissed' || f.resolvedAt != null;
                    final attention = [
                      for (final f in w.findings)
                        if (!closed(f)) f,
                    ];
                    final finished = [
                      for (final f in w.findings)
                        if (closed(f)) f,
                    ];
                    Widget capped(List<HrFinding> findings, String key) => CappedList(
                      count: findings.length,
                      cap: 3,
                      toggleKey: key,
                      row: (i) => row(findings[i]),
                      showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${findings.length}'}),
                      showFewerLabel: context.t(HrCommon.showFewer),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (attention.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCommon.needsYou),
                            count: attention.length,
                            toggleKey: 'findings-attention',
                            open: true,
                            child: capped(attention, 'findings-attention-cap'),
                          ),
                        if (finished.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCommon.finished),
                            count: finished.length,
                            toggleKey: 'findings-finished',
                            child: capped(finished, 'findings-finished-cap'),
                          ),
                      ],
                    );
                  },
                ),
              TextButton.icon(
                key: const ValueKey('add-finding'),
                onPressed: () => _push(context, FindingForm(workspace: w)),
                icon: const Icon(LucideIcons.plus),
                label: Text(context.t(HrCompliance.addFinding)),
              ),
            ],
          ),
          HrCard(
            title: context.t(HrCompliance.obligations),
            children: [
              if (w.obligations.isEmpty) Quiet(context.t(HrCompliance.obligationsEmpty)),
              if (w.obligations.isNotEmpty)
                Builder(
                  builder: (context) {
                    Widget row(HrObligation o) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(o.title),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              context.t(obligationStatusName(o.status)),
                              if (o.dueOn != null) '${context.t(HrCompliance.due)} ${o.dueOn}',
                              if (o.ownerName != null) o.ownerName!,
                            ].join(' · '),
                            style: TextStyle(color: t.text2),
                          ),
                          SyncLine(
                            pending: o.pendingSync,
                            error: o.syncError,
                            workspace: w,
                            kind: 'obligation',
                            id: o.id,
                          ),
                        ],
                      ),
                      onTap: () => _push(context, ObligationForm(workspace: w, obligation: o)),
                    );
                    final attention = [
                      for (final o in w.obligations)
                        if (o.status != 'ok') o,
                    ];
                    final finished = [
                      for (final o in w.obligations)
                        if (o.status == 'ok') o,
                    ];
                    Widget capped(List<HrObligation> obligations, String key) => CappedList(
                      count: obligations.length,
                      cap: 3,
                      toggleKey: key,
                      row: (i) => row(obligations[i]),
                      showAllLabel: () =>
                          context.tf(HrCommon.showAll, {'n': '${obligations.length}'}),
                      showFewerLabel: context.t(HrCommon.showFewer),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (attention.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCommon.needsYou),
                            count: attention.length,
                            toggleKey: 'obligations-attention',
                            open: true,
                            child: capped(attention, 'obligations-attention-cap'),
                          ),
                        if (finished.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCommon.finished),
                            count: finished.length,
                            toggleKey: 'obligations-finished',
                            child: capped(finished, 'obligations-finished-cap'),
                          ),
                      ],
                    );
                  },
                ),
              if (w.writes)
                TextButton.icon(
                  key: const ValueKey('add-obligation'),
                  onPressed: () => _push(context, ObligationForm(workspace: w)),
                  icon: const Icon(LucideIcons.plus),
                  label: Text(context.t(HrCompliance.addObligation)),
                ),
            ],
          ),
        ],
      );
    },
  );
}

class FindingForm extends StatefulWidget {
  const FindingForm({super.key, required this.workspace, this.finding});
  final Workspace workspace;
  final HrFinding? finding;

  @override
  State<FindingForm> createState() => _FindingFormState();
}

class _FindingFormState extends State<FindingForm> {
  late final _title = TextEditingController(text: widget.finding?.title);
  late final _details = TextEditingController(text: widget.finding?.description);
  late final _todo = TextEditingController(text: widget.finding?.recommendation);
  late String _severity = widget.finding?.severity ?? 'medium';
  late String _status = widget.finding?.status ?? 'open';
  Msg? _error;

  @override
  void dispose() {
    for (final c in [_title, _details, _todo]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.finding;
    try {
      await widget.workspace.saveFinding(
        HrFinding(
          id: e?.id ?? '',
          title: _title.text,
          description: _text(_details),
          recommendation: _text(_todo),
          severity: _severity,
          category: e?.category ?? 'general',
          status: _status,
          resolvedAt: e?.resolvedAt,
          createdAt: e?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    }
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    title: widget.finding?.title ?? context.t(HrCompliance.addFinding),
    children: [
      _field(context, HrCompliance.findingTitle, _title, key: const ValueKey('finding-title')),
      _field(context, HrCompliance.description, _details, lines: 2),
      _field(context, HrCompliance.recommendation, _todo, lines: 2),
      ChoiceField(
        label: HrCompliance.severity,
        value: _severity,
        options: _severities,
        name: levelName,
        onChanged: (v) => setState(() => _severity = v!),
      ),
      _gap(),
      ChoiceField(
        label: HrRecords.status,
        value: _status,
        options: const ['open', 'accepted', 'in_progress', 'resolved', 'dismissed'],
        name: findingStatusName,
        onChanged: (v) => setState(() => _status = v!),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.lg),
      FilledButton(
        key: const ValueKey('save-finding'),
        onPressed: _save,
        child: Text(context.t(HrAccess.save)),
      ),
    ],
  );
}

class ObligationForm extends StatefulWidget {
  const ObligationForm({super.key, required this.workspace, this.obligation});
  final Workspace workspace;
  final HrObligation? obligation;

  @override
  State<ObligationForm> createState() => _ObligationFormState();
}

class _ObligationFormState extends State<ObligationForm> {
  late final _title = TextEditingController(text: widget.obligation?.title);
  late final _area = TextEditingController(text: widget.obligation?.area);
  late final _recurrence = TextEditingController(text: widget.obligation?.recurrence);
  late final _owner = TextEditingController(text: widget.obligation?.ownerName);
  late final _evidence = TextEditingController(text: widget.obligation?.evidence);
  late String _status = widget.obligation?.status ?? 'needs_evidence';
  late String? _due = widget.obligation?.dueOn;
  Msg? _error;

  @override
  void dispose() {
    for (final c in [_title, _area, _recurrence, _owner, _evidence]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final e = widget.obligation;
    try {
      await widget.workspace.saveObligation(
        HrObligation(
          id: e?.id ?? '',
          title: _title.text,
          area: _text(_area),
          jurisdiction: e?.jurisdiction,
          dueOn: _due,
          recurrence: _text(_recurrence),
          ownerName: _text(_owner),
          status: _status,
          evidence: _text(_evidence),
          createdAt: e?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final writes = widget.workspace.writes;
    return _Sheet(
      title: widget.obligation?.title ?? context.t(HrCompliance.addObligation),
      children: [
        if (!writes) ...[Quiet(context.t(HrAccess.readOnly)), _gap()],
        _field(
          context,
          HrCompliance.obligationTitle,
          _title,
          key: const ValueKey('obligation-title'),
          enabled: writes,
        ),
        _field(context, HrCompliance.area, _area, enabled: writes),
        _field(context, HrCompliance.recurrence, _recurrence, enabled: writes),
        _field(context, HrCompliance.owner, _owner, enabled: writes),
        DateField(
          label: HrCompliance.due,
          value: _due,
          onChanged: (v) => setState(() => _due = v),
          enabled: writes,
        ),
        _gap(),
        ChoiceField(
          label: HrRecords.status,
          value: _status,
          options: const ['needs_evidence', 'in_progress', 'ok'],
          name: obligationStatusName,
          onChanged: (v) => setState(() => _status = v!),
          enabled: writes,
        ),
        _gap(),
        _field(context, HrCompliance.evidence, _evidence, lines: 2, enabled: writes),
        if (_error != null) FormError(context.t(_error!)),
        if (writes) ...[
          const SizedBox(height: Space.lg),
          FilledButton(
            key: const ValueKey('save-obligation'),
            onPressed: _save,
            child: Text(context.t(HrAccess.save)),
          ),
        ],
      ],
    );
  }
}

// ----------------------------------------------------------- notifications

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Msg? _error;

  Future<void> _mark(String? id) async {
    try {
      await widget.workspace.markRead(id);
      if (mounted) setState(() => _error = null);
    } on Failure {
      if (mounted) setState(() => _error = HrCompliance.readNeedsNetwork);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      final all = widget.workspace.notifications;
      return _Sheet(
        title: context.t(HrCompliance.notifications),
        actions: [
          if (widget.workspace.unread > 0)
            TextButton(
              key: const ValueKey('mark-all-read'),
              onPressed: () => _mark(null),
              child: Text(context.t(HrCompliance.markAllRead)),
            ),
        ],
        children: [
          if (_error != null) FormError(context.t(_error!)),
          if (all.isEmpty)
            HrCard(children: [Quiet(context.t(HrCompliance.notificationsEmpty))])
          else
            HrCard(
              children: [
                Builder(
                  builder: (context) {
                    Widget row(HrNotification n) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        n.readAt == null ? LucideIcons.dot : LucideIcons.check,
                        color: n.readAt == null ? t.signal : t.text3,
                      ),
                      title: Text(context.isFrench ? n.titleFr : n.titleEn),
                      subtitle: (context.isFrench ? n.bodyFr : n.bodyEn) == null
                          ? null
                          : Text(context.isFrench ? n.bodyFr! : n.bodyEn!),
                      onTap: n.readAt == null ? () => _mark(n.id) : null,
                    );
                    final unread = [
                      for (final n in all)
                        if (n.readAt == null) n,
                    ];
                    final read = [
                      for (final n in all)
                        if (n.readAt != null) n,
                    ];
                    Widget capped(List<HrNotification> notes, String key) => CappedList(
                      count: notes.length,
                      cap: 3,
                      toggleKey: key,
                      row: (i) => row(notes[i]),
                      showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${notes.length}'}),
                      showFewerLabel: context.t(HrCommon.showFewer),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (unread.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCommon.unread),
                            count: unread.length,
                            toggleKey: 'notifications-unread',
                            open: true,
                            child: capped(unread, 'notifications-unread-cap'),
                          ),
                        if (read.isNotEmpty)
                          Disclosure(
                            title: context.t(HrCommon.read),
                            count: read.length,
                            toggleKey: 'notifications-read',
                            child: capped(read, 'notifications-read-cap'),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
        ],
      );
    },
  );
}
