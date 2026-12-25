// Work (ADR-0023; the specs' MODULES.md): the task queue, plans that become
// tasks when activated, workflows and the runs the server wrote, and the
// approvals lane. Every move is the core's: a task's status, a plan's
// activation, a step's place, an approval's decision (once, by a manager
// or above who didn't ask). The app asks and says the refusal.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'helm.dart';
import 'ui.dart';
import 'workspace.dart';

/// A task's line: its status (or late), its due day, who does it.
String taskLine(BuildContext context, Workspace w, OpsTask t) => [
  if (t.overdue)
    context.t(OpsTasks.late)
  else
    context.t(OpsTasks.statuses[t.status] ?? OpsTasks.statuses['open']!),
  if (t.dueAt != null) context.tf(OpsTasks.dueOn, {'day': day(context, t.dueAt)}),
  memberWords(context, w, t.assigneeMemberId),
].where((s) => s.isNotEmpty).join(' · ');

class WorkScreen extends StatefulWidget {
  const WorkScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<WorkScreen> createState() => _WorkScreenState();
}

class _WorkScreenState extends State<WorkScreen> {
  bool _mine = false;

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) {
        final tasks = [
          for (final t in w.tasks)
            if (!_mine || w.isMe(t.assigneeMemberId)) t,
        ];
        String workflowTitle(String id) =>
            w.workflows.where((x) => x.id == id).firstOrNull?.title ?? '';
        return OpsPage(
          title: context.t(OpsCommon.work),
          actions: [HelmButton(workspace: w)],
          children: [
            OpsCard(
              title: context.t(OpsTasks.title),
              trailing: addButton(
                context,
                w,
                'task',
                'new-task',
                OpsTasks.newOne,
                () => TaskForm(workspace: w),
              ),
              children: [
                Wrap(
                  spacing: Space.sm,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('tasks-all'),
                      label: Text(context.t(OpsCommon.all)),
                      selected: !_mine,
                      onSelected: (_) => setState(() => _mine = false),
                    ),
                    ChoiceChip(
                      key: const ValueKey('tasks-mine'),
                      label: Text(context.t(OpsTasks.mine)),
                      selected: _mine,
                      onSelected: (_) {
                        Feel.selection();
                        setState(() => _mine = true);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: Space.sm),
                if (tasks.isEmpty) Quiet(context.t(OpsTasks.empty)),
                for (final t in tasks)
                  RecordTile(
                    key: ValueKey('task-${t.id}'),
                    title: t.title,
                    subtitle: taskLine(context, w, t),
                    pending: t.pendingSync,
                    error: t.syncError,
                    workspace: w,
                    kind: 'task',
                    id: t.id,
                    leading: Icon(
                      t.status == 'done'
                          ? LucideIcons.circleCheck
                          : t.overdue
                          ? LucideIcons.circleAlert
                          : LucideIcons.circle,
                      color: t.overdue ? DutivaTokens.of(context).neg : null,
                    ),
                    onTap: () => open(context, TaskForm(workspace: w, task: t)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsApprovals.title),
              children: [
                if (w.approvals.isEmpty) Quiet(context.t(OpsApprovals.empty)),
                for (final a in w.approvals)
                  RecordTile(
                    key: ValueKey('approval-${a.id}'),
                    title: approvalTitle(context, w, a),
                    subtitle: [
                      context.t(
                        OpsApprovals.statuses[a.status] ?? OpsApprovals.statuses['pending']!,
                      ),
                      context.tf(OpsApprovals.requestedBy, {
                        'who': memberWords(context, w, a.requestedByMemberId),
                      }),
                    ].join(' · '),
                    pending: a.pendingSync,
                    error: a.syncError,
                    workspace: w,
                    kind: 'approval',
                    id: a.id,
                    onTap: () => open(context, ApprovalScreen(workspace: w, approval: a)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsPlans.title),
              trailing: addButton(
                context,
                w,
                'plan',
                'new-plan',
                OpsPlans.newOne,
                () => PlanForm(workspace: w),
              ),
              children: [
                ?helmDraftButton(context, w, HelmDraftKind.plan),
                if (w.plans.isEmpty) Quiet(context.t(OpsPlans.empty)),
                for (final p in w.plans)
                  RecordTile(
                    key: ValueKey('plan-${p.id}'),
                    title: p.title,
                    subtitle: context.t(OpsPlans.statuses[p.status] ?? OpsPlans.statuses['draft']!),
                    pending: p.pendingSync,
                    error: p.syncError,
                    workspace: w,
                    kind: 'plan',
                    id: p.id,
                    onTap: () => open(context, PlanForm(workspace: w, plan: p)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsWorkflows.title),
              trailing: addButton(
                context,
                w,
                'workflow',
                'new-workflow',
                OpsWorkflows.newOne,
                () => WorkflowForm(workspace: w),
              ),
              children: [
                if (w.workflows.isEmpty) Quiet(context.t(OpsWorkflows.empty)),
                for (final f in w.workflows)
                  RecordTile(
                    key: ValueKey('workflow-${f.id}'),
                    title: f.title,
                    subtitle: workflowLine(context, f),
                    pending: f.pendingSync,
                    error: f.syncError,
                    workspace: w,
                    kind: 'workflow',
                    id: f.id,
                    onTap: () => open(context, WorkflowForm(workspace: w, workflow: f)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsWorkflows.runs),
              children: [
                Quiet(context.t(OpsWorkflows.runsNote)),
                const SizedBox(height: Space.sm),
                if (w.workflowRuns.isEmpty) Quiet(context.t(OpsWorkflows.noRuns)),
                for (final r in w.workflowRuns)
                  ListTile(
                    key: ValueKey('run-${r.id}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(workflowTitle(r.workflowId)),
                    subtitle: Text(
                      [
                        context.t(
                          OpsWorkflows.runStatuses[r.status] ??
                              OpsWorkflows.runStatuses['running']!,
                        ),
                        if (r.firedAt != null) formatWhen(r.firedAt!, french: context.isFrench),
                        ?r.error,
                      ].join(' · '),
                    ),
                  ),
              ],
            ),
            Quiet(context.t(OpsCommon.recordsNote)),
          ],
        );
      },
    );
  }
}

/// A workflow's schedule in words.
String workflowLine(BuildContext context, OpsWorkflow f) {
  final every = f.recurrenceEvery;
  final schedule = every == null
      ? context.t(OpsWorkflows.byHand)
      : context.tf(OpsWorkflows.every, {
          'n': '$every',
          'unit': context.t(OpsTasks.unitWords[f.recurrenceUnit] ?? OpsTasks.unitWords['week']!),
        });
  return f.active ? schedule : '$schedule · ${context.t(OpsWorkflows.inactive)}';
}

/// What an approval is about, as a person would call it.
String approvalTitle(BuildContext context, Workspace w, OpsApproval a) {
  final kind = context.t(OpsTables.names[a.subjectType] ?? OpsApprovals.subject);
  final title = w.titleOf(a.subjectType, a.subjectId);
  return title == null || title.isEmpty ? kind : '$kind: $title';
}

/// Reads a whole number typed in a field; null when blank. Anything else
/// is the core's own refusal, said in its words.
int? wholeNumber(TextEditingController c, String code) {
  final t = c.text.trim();
  if (t.isEmpty) return null;
  final n = int.tryParse(t);
  if (n == null) throw Failure(kind: FailureKind.invalidOps, code: code);
  return n;
}

class TaskForm extends StatefulWidget {
  const TaskForm({super.key, required this.workspace, this.task});
  final Workspace workspace;
  final OpsTask? task;

  @override
  State<TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<TaskForm> {
  late OpsTask? t = widget.task;
  late final _title = TextEditingController(text: t?.title);
  late final _due = TextEditingController(text: dayPart(t?.dueAt));
  late final _every = TextEditingController(text: t?.recurrenceEvery?.toString());
  late final _until = TextEditingController(text: t?.recurrenceUntil);
  late String? _assignee = t == null ? widget.workspace.myId : t!.assigneeMemberId;
  late String _priority = t?.priority.isNotEmpty == true ? t!.priority : 'normal';
  late String _status = t?.status.isNotEmpty == true ? t!.status : 'open';
  late String _unit = t?.recurrenceUnit.isNotEmpty == true ? t!.recurrenceUnit : 'week';

  @override
  void dispose() {
    for (final c in [_title, _due, _every, _until]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _move(String status) async {
    final w = widget.workspace;
    final id = t?.id;
    if (id == null) return;
    final ok = await attempt(context, () => w.core.setTaskStatus(id, status));
    if (!ok) return;
    await w.changed();
    if (mounted) {
      setState(() {
        t = w.tasks.where((x) => x.id == id).firstOrNull ?? t;
        _status = t?.status ?? status;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final closed = t != null && (t!.status == 'done' || t!.status == 'cancelled');
    final activationPreview = t?.activationPreview == true;
    return OpsForm(
      workspace: w,
      title: t?.title ?? context.t(OpsTasks.newOne),
      kind: 'task',
      id: t?.id,
      approvalSubject: activationPreview ? null : 'tasks',
      linkType: activationPreview ? null : 'tasks',
      allowDelete: !activationPreview,
      locked: activationPreview
          ? context.t(OpsTasks.previewNote)
          : closed
          ? '${context.t(OpsTasks.statuses[t!.status]!)}. ${context.t(OpsTasks.finalNote)}'
          : null,
      save: () => w.core.saveTask(
        OpsTask(
          id: t?.id ?? '',
          title: _title.text,
          assigneeMemberId: _assignee,
          dueAt: keptInstant(_due, t?.dueAt),
          status: _status,
          priority: _priority,
          sourceType: t?.sourceType,
          sourceId: t?.sourceId,
          recurrenceEvery: wholeNumber(_every, 'bad_recurrence'),
          recurrenceUnit: _unit,
          recurrenceUntil: orNull(_until),
          overdue: false,
          createdAt: t?.createdAt,
          activationPreview: t?.activationPreview ?? false,
          pendingSync: false,
        ),
      ),
      fields: [
        if (t?.sourceType case final s?) ...[
          Quiet(
            context.tf(OpsTasks.source, {'what': context.t(OpsTasks.sources[s] ?? OpsTasks.title)}),
          ),
          const SizedBox(height: Space.md),
        ],
        Field('task-title', OpsTasks.name, _title),
        MemberChoice(
          'task-assignee',
          OpsTasks.assignee,
          _assignee,
          w,
          (v) => setState(() => _assignee = v),
        ),
        DateField('task-due', OpsTasks.due, _due),
        Choice(
          'task-priority',
          OpsTasks.priority,
          _priority,
          OpsTasks.priorities,
          (v) => setState(() => _priority = v ?? 'normal'),
        ),
        if (t == null)
          Choice('task-status', OpsTasks.status, _status, {
            for (final s in const ['open', 'in_progress', 'blocked']) s: OpsTasks.statuses[s]!,
          }, (v) => setState(() => _status = v ?? 'open')),
        Field(
          'task-every',
          OpsTasks.repeats,
          _every,
          type: TextInputType.number,
          note: OpsTasks.repeatsNote,
        ),
        Choice(
          'task-unit',
          OpsTasks.unit,
          _unit,
          OpsTasks.units,
          (v) => setState(() => _unit = v ?? 'week'),
        ),
        DateField('task-until', OpsTasks.until, _until),
      ],
      after: [
        if (t != null && !closed && !activationPreview && w.writesKind('task'))
          Moves(
            keyName: 'task-move',
            label: OpsTasks.moveTo,
            current: t!.status,
            options: OpsTasks.statuses,
            onMove: _move,
          ),
      ],
    );
  }
}

class PlanForm extends StatefulWidget {
  const PlanForm({super.key, required this.workspace, this.plan});
  final Workspace workspace;
  final OpsPlan? plan;

  @override
  State<PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<PlanForm> {
  late OpsPlan? p = widget.plan;
  late final _title = TextEditingController(text: p?.title);
  late String _status = p?.status.isNotEmpty == true ? p!.status : 'draft';
  List<OpsPlanStep> _steps = const [];

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    _title.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final id = p?.id;
    if (id == null) return;
    final steps = await widget.workspace.core.planSteps(id);
    if (mounted) {
      setState(() {
        _steps = steps;
        p = widget.workspace.plans.where((x) => x.id == id).firstOrNull ?? p;
      });
    }
  }

  Future<void> _moveStep(OpsPlanStep s, int position) async {
    final w = widget.workspace;
    if (await attempt(context, () => w.core.movePlanStep(s.id, position))) await w.changed();
  }

  Future<void> _activate() async {
    final w = widget.workspace;
    final id = p?.id;
    if (id == null) return;
    final start = await pickDay(context, initial: dayOf(), help: context.t(OpsPlans.activateAsk));
    if (start == null || !mounted) return;
    final yes = await confirm(
      context,
      key: 'activate',
      title: context.t(OpsPlans.activateAsk),
      body: context.t(OpsPlans.activateBody),
      action: OpsPlans.activate,
    );
    if (!yes || !mounted) return;
    var made = 0;
    final ok = await attempt(context, () async {
      made = (await w.core.activatePlan(id, start)).length;
    });
    if (!ok || !mounted) return;
    setState(() => _status = 'active');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            made == 1
                ? context.t(OpsPlans.activatedOne)
                : context.tf(OpsPlans.activated, {'n': '$made'}),
          ),
        ),
      );
    await w.changed();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final writes = w.writesKind('plan');
    final statuses = {
      for (final s in const ['draft', 'proposed', 'completed', 'archived'])
        s: OpsPlans.statuses[s]!,
      if (_status == 'active') 'active': OpsPlans.statuses['active']!,
    };
    return OpsForm(
      workspace: w,
      title: p?.title ?? context.t(OpsPlans.newOne),
      kind: 'plan',
      id: p?.id,
      approvalSubject: 'plans',
      linkType: 'plans',
      locked: p?.status == 'archived' ? context.t(OpsPlans.statuses['archived']!) : null,
      reopen: (id) => PlanForm(workspace: w, plan: w.plans.where((x) => x.id == id).firstOrNull),
      save: () => w.core.savePlan(
        OpsPlan(
          id: p?.id ?? '',
          title: _title.text,
          status: _status,
          origin: p?.origin ?? 'manual',
          activatedAt: p?.activatedAt,
          createdAt: p?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('plan-title', OpsPlans.name, _title),
        Choice(
          'plan-status',
          OpsPlans.status,
          _status,
          statuses,
          (v) => setState(() => _status = v ?? 'draft'),
        ),
        if (p?.activatedAt case final at?)
          Quiet(context.tf(OpsPlans.activatedOn, {'day': day(context, at)})),
        if (p == null) Quiet(context.t(OpsPlans.saveFirst)),
      ],
      after: [
        OpsCard(
          key: const ValueKey('plan-steps'),
          title: context.t(OpsPlans.steps),
          trailing: writes && p != null
              ? IconButton(
                  key: const ValueKey('new-step'),
                  tooltip: context.t(OpsPlans.newStep),
                  icon: const Icon(LucideIcons.plus),
                  onPressed: () => open(context, PlanStepForm(workspace: w, planId: p!.id)),
                )
              : null,
          children: [
            if (_steps.isEmpty) Quiet(context.t(OpsPlans.noSteps)),
            for (final (i, s) in _steps.indexed)
              ListTile(
                key: ValueKey('step-${s.id}'),
                contentPadding: EdgeInsets.zero,
                leading: Text('${i + 1}', style: Theme.of(context).textTheme.titleMedium),
                title: Text(s.title),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        context.tf(OpsPlans.offsetLine, {'n': '${s.offsetDays}'}),
                        memberWords(context, w, s.defaultAssigneeMemberId),
                      ].where((x) => x.isNotEmpty).join(' · '),
                    ),
                    SyncLine(
                      pending: s.pendingSync,
                      error: s.syncError,
                      useServerKey: ValueKey('use-server-plan-step-${s.id}'),
                      tryDeviceKey: ValueKey('try-device-plan-step-${s.id}'),
                      onUseServer: () async {
                        if (await attempt(context, () => w.core.useServerRow('plan_step', s.id))) {
                          await w.changed();
                        }
                      },
                      onTryDevice: () async {
                        if (await attempt(context, () => w.core.keepLocalRow('plan_step', s.id))) {
                          await w.changed();
                        }
                      },
                    ),
                  ],
                ),
                onTap: () => open(context, PlanStepForm(workspace: w, planId: s.planId, step: s)),
                trailing: writes
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: ValueKey('step-up-${s.id}'),
                            tooltip: context.t(OpsPlans.moveUp),
                            icon: const Icon(LucideIcons.arrowUp),
                            onPressed: i == 0 ? null : () => _moveStep(s, i),
                          ),
                          IconButton(
                            key: ValueKey('step-down-${s.id}'),
                            tooltip: context.t(OpsPlans.moveDown),
                            icon: const Icon(LucideIcons.arrowDown),
                            onPressed: i == _steps.length - 1 ? null : () => _moveStep(s, i + 2),
                          ),
                        ],
                      )
                    : null,
              ),
          ],
        ),
        if (writes && (p?.status == 'draft' || p?.status == 'proposed'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonalIcon(
              key: const ValueKey('plan-activate'),
              icon: const Icon(LucideIcons.play),
              label: Text(context.t(OpsPlans.activate)),
              onPressed: _activate,
            ),
          ),
      ],
    );
  }
}

class PlanStepForm extends StatefulWidget {
  const PlanStepForm({super.key, required this.workspace, required this.planId, this.step});
  final Workspace workspace;
  final String planId;
  final OpsPlanStep? step;

  @override
  State<PlanStepForm> createState() => _PlanStepFormState();
}

class _PlanStepFormState extends State<PlanStepForm> {
  late final s = widget.step;
  late final _title = TextEditingController(text: s?.title);
  late final _offset = TextEditingController(text: '${s?.offsetDays ?? 0}');
  late String? _assignee = s?.defaultAssigneeMemberId;

  @override
  void dispose() {
    _title.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: s?.title ?? context.t(OpsPlans.newStep),
      kind: 'plan_step',
      id: s?.id,
      save: () => w.core.savePlanStep(
        OpsPlanStep(
          id: s?.id ?? '',
          planId: widget.planId,
          position: s?.position ?? 0,
          title: _title.text,
          offsetDays: wholeNumber(_offset, 'bad_offset') ?? 0,
          defaultAssigneeMemberId: _assignee,
          createdAt: s?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('step-title', OpsPlans.stepTitle, _title),
        Field('step-offset', OpsPlans.offset, _offset, type: TextInputType.number),
        MemberChoice(
          'step-assignee',
          OpsPlans.defaultAssignee,
          _assignee,
          w,
          (v) => setState(() => _assignee = v),
        ),
      ],
    );
  }
}

class WorkflowForm extends StatefulWidget {
  const WorkflowForm({super.key, required this.workspace, this.workflow});
  final Workspace workspace;
  final OpsWorkflow? workflow;

  @override
  State<WorkflowForm> createState() => _WorkflowFormState();
}

class _WorkflowFormState extends State<WorkflowForm> with Redraws {
  @override
  Workspace get redrawOn => widget.workspace;

  late final f = widget.workflow;
  late final _title = TextEditingController(text: f?.title);
  late final _steps = TextEditingController(text: f?.steps.join('\n'));
  late final _every = TextEditingController(text: f?.recurrenceEvery?.toString());
  late final _until = TextEditingController(text: f?.recurrenceUntil);
  late String _unit = f?.recurrenceUnit.isNotEmpty == true ? f!.recurrenceUnit : 'week';
  late bool _active = f?.active ?? true;

  @override
  void dispose() {
    for (final c in [_title, _steps, _every, _until]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final runs = [
      for (final r in w.workflowRuns)
        if (r.workflowId == f?.id) r,
    ];
    return OpsForm(
      workspace: w,
      title: f?.title ?? context.t(OpsWorkflows.newOne),
      kind: 'workflow',
      id: f?.id,
      approvalSubject: 'workflows',
      linkType: 'workflows',
      save: () => w.core.saveWorkflow(
        OpsWorkflow(
          id: f?.id ?? '',
          title: _title.text,
          steps: [
            for (final s in _steps.text.split('\n'))
              if (s.trim().isNotEmpty) s.trim(),
          ],
          recurrenceEvery: wholeNumber(_every, 'bad_recurrence'),
          recurrenceUnit: _unit,
          recurrenceUntil: orNull(_until),
          active: _active,
          createdAt: f?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('workflow-title', OpsWorkflows.name, _title),
        Field('workflow-steps', OpsWorkflows.steps, _steps, lines: 4),
        Field(
          'workflow-every',
          OpsTasks.repeats,
          _every,
          type: TextInputType.number,
          note: OpsTasks.repeatsNote,
        ),
        Choice(
          'workflow-unit',
          OpsTasks.unit,
          _unit,
          OpsTasks.units,
          (v) => setState(() => _unit = v ?? 'week'),
        ),
        DateField('workflow-until', OpsTasks.until, _until),
        SwitchListTile.adaptive(
          key: const ValueKey('workflow-active'),
          contentPadding: EdgeInsets.zero,
          title: Text(context.t(OpsWorkflows.active)),
          value: _active,
          onChanged: (v) {
            Feel.selection();
            setState(() => _active = v);
          },
        ),
      ],
      after: [
        if (f case final wf? when wf.active && w.writesKind('task'))
          StartWorkflowCard(workspace: w, workflowId: wf.id),
        OpsCard(
          title: context.t(OpsWorkflows.runs),
          children: [
            if (runs.isEmpty) Quiet(context.t(OpsWorkflows.noRuns)),
            for (final r in runs)
              ListTile(
                key: ValueKey('workflow-run-${r.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  context.t(
                    OpsWorkflows.runStatuses[r.status] ?? OpsWorkflows.runStatuses['running']!,
                  ),
                ),
                subtitle: Text(
                  [
                    if (r.firedAt != null) formatWhen(r.firedAt!, french: context.isFrench),
                    if (r.createdBy case final by?)
                      if (w.team.where((t) => t.userId == by).firstOrNull case final t?)
                        memberWords(context, w, t.id),
                    if ((r.subjectType, r.subjectId) case (final t?, final i?))
                      if (w.titleOf(t, i) case final title?)
                        context.tf(OpsWorkflows.runAbout, {'title': title}),
                    ?r.error,
                  ].join(' · '),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Fires a workflow by hand (online), about one record or none: the server
/// writes the run and each step becomes an open task.
class StartWorkflowCard extends StatefulWidget {
  const StartWorkflowCard({super.key, required this.workspace, required this.workflowId});
  final Workspace workspace;
  final String workflowId;

  @override
  State<StartWorkflowCard> createState() => _StartWorkflowCardState();
}

class _StartWorkflowCardState extends State<StartWorkflowCard> {
  String? _table;
  String? _record;

  Future<void> _start() async {
    final w = widget.workspace;
    final ok = await attempt(
      context,
      () => w.core.startWorkflow(widget.workflowId, _table, _table == null ? null : _record),
    );
    if (!ok) return;
    await w.changed();
    if (mounted) say(context, OpsWorkflows.started);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsCard(
      key: const ValueKey('workflow-start'),
      title: context.t(OpsWorkflows.start),
      children: [
        Quiet(context.t(OpsWorkflows.startNote)),
        const SizedBox(height: Space.sm),
        RecordChoice(
          'workflow-about-kind',
          OpsWorkflows.aboutKind,
          _table,
          [
            for (final k in w.linkable)
              (k.table, context.t(OpsTables.names[k.table] ?? OpsTables.names['tasks']!)),
          ],
          (v) => setState(() {
            _table = v;
            _record = null;
          }),
        ),
        if (_table case final t?)
          RecordChoice(
            'workflow-about',
            OpsWorkflows.about,
            _record,
            w.recordsOf(t),
            (v) => setState(() => _record = v),
          ),
        FilledButton.tonalIcon(
          key: const ValueKey('workflow-start-now'),
          icon: const Icon(LucideIcons.play),
          label: Text(context.t(OpsWorkflows.start)),
          onPressed: _start,
        ),
      ],
    );
  }
}

/// One approval: what it is about, who asked, and the decision (once, by
/// a manager or above who didn't ask; the core says when not).
class ApprovalScreen extends StatefulWidget {
  const ApprovalScreen({super.key, required this.workspace, required this.approval});
  final Workspace workspace;
  final OpsApproval approval;

  @override
  State<ApprovalScreen> createState() => _ApprovalScreenState();
}

class _ApprovalScreenState extends State<ApprovalScreen> {
  late OpsApproval a = widget.approval;
  final _note = TextEditingController();
  Msg? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _decide(bool approve) async {
    final w = widget.workspace;
    try {
      await w.core.decideApproval(a.id, approve, _note.text);
      Feel.commit();
      await w.changed();
      if (!mounted) return;
      say(context, OpsApprovals.decided);
      setState(() {
        _error = null;
        a = w.approvals.where((x) => x.id == a.id).firstOrNull ?? a;
      });
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final known = w.titleOf(a.subjectType, a.subjectId) != null;
    return OpsScreen(
      title: context.t(OpsApprovals.title),
      actions: [
        if (w.deletesKind('approval')) DeleteAction(workspace: w, kind: 'approval', id: a.id),
      ],
      children: [
        OpsCard(
          children: [
            Text(approvalTitle(context, w, a), style: Theme.of(context).textTheme.titleMedium),
            if (!known) Quiet(context.t(OpsApprovals.gone)),
            const SizedBox(height: Space.sm),
            Text(
              context.t(OpsApprovals.statuses[a.status] ?? OpsApprovals.statuses['pending']!),
              key: const ValueKey('approval-status'),
            ),
            Quiet(
              context.tf(OpsApprovals.requestedBy, {
                'who': memberWords(context, w, a.requestedByMemberId),
              }),
            ),
            if (a.decidedAt != null)
              Quiet(
                context.tf(OpsApprovals.decidedBy, {
                  'who': memberWords(context, w, a.decidedByMemberId),
                  'when': day(context, a.decidedAt),
                }),
              ),
            if (a.note.isNotEmpty) ...[const SizedBox(height: Space.sm), Text(a.note)],
            SyncLine(
              pending: a.pendingSync,
              error: a.syncError,
              useServerKey: ValueKey('use-server-approval-${a.id}'),
              tryDeviceKey: ValueKey('try-device-approval-${a.id}'),
              onUseServer: () async {
                if (await attempt(context, () => w.core.useServerRow('approval', a.id))) {
                  await w.changed();
                }
              },
              onTryDevice: () async {
                if (await attempt(context, () => w.core.keepLocalRow('approval', a.id))) {
                  await w.changed();
                }
              },
            ),
          ],
        ),
        if (a.status == 'pending' && w.writes('work')) ...[
          Field('decision-note', OpsApprovals.decisionNote, _note, lines: 2),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              FilledButton(
                key: const ValueKey('approve'),
                onPressed: () => _decide(true),
                child: Text(context.t(OpsApprovals.approve)),
              ),
              OutlinedButton(
                key: const ValueKey('reject'),
                onPressed: () => _decide(false),
                child: Text(context.t(OpsApprovals.reject)),
              ),
            ],
          ),
          if (_error != null) FormError(context.t(_error!)),
        ],
      ],
    );
  }
}
