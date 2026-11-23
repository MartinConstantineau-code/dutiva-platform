// People and cases (ADR-0020): lists read from the device's copy, forms
// that save through the core (its rules refuse what is wrong, by code), and
// a case's notes. Writers (owner, admin) see the add and edit controls;
// everyone else reads, and is told why. A case is about a person: its page
// carries the care edge and a reminder to write with them in mind.

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'screens.dart';
import 'more_records.dart' show PersonRecords;
import 'sign_in.dart' show FormError;
import 'workspace.dart';

const _jurisdictions = [
  'Ontario',
  'Quebec',
  'British Columbia',
  'Alberta',
  'Federal',
  'Remote Federal',
];

Msg _jurisdictionName(String j) => switch (j) {
  'Quebec' => const Msg('Québec', 'Québec'),
  'British Columbia' => const Msg('British Columbia', 'Colombie-Britannique'),
  'Alberta' => const Msg('Alberta', 'Alberta'),
  'Federal' => const Msg('Federal', 'Fédéral'),
  'Remote Federal' => const Msg('Federal, remote', 'Fédéral, à distance'),
  _ => const Msg('Ontario', 'Ontario'),
};

Msg _personStatus(String s) => switch (s) {
  'on_leave' => HrRecords.onLeave,
  'terminated' => HrRecords.terminated,
  _ => HrRecords.active,
};

Msg _employmentName(String t) => switch (t) {
  'part_time' => HrRecords.partTime,
  'contract' => HrRecords.contract,
  'intern' => HrRecords.intern,
  _ => HrRecords.fullTime,
};

Msg _caseType(String t) => switch (t) {
  'Termination' => HrRecords.termination,
  'Accommodation' => HrRecords.accommodation,
  'Onboarding' => HrRecords.onboarding,
  _ => HrRecords.performance,
};

Msg _caseStatus(String s) => switch (s) {
  'in_review' => HrRecords.caseInReview,
  'resolved' => HrRecords.caseResolved,
  _ => HrRecords.caseOpen,
};

/// "Waiting to sync", or the server's refusal, under a record.
class SyncLine extends StatelessWidget {
  const SyncLine({super.key, required this.pending, this.error});
  final bool pending;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    if (error != null) {
      return Text(context.tf(HrAccess.refused, {'code': error!}), style: TextStyle(color: t.neg));
    }
    if (!pending) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.cloudUpload, size: 14, color: t.text3),
        const SizedBox(width: Space.xs),
        Flexible(
          child: Text(context.t(HrAccess.pending), style: TextStyle(color: t.text3, fontSize: 13)),
        ),
      ],
    );
  }
}

/// A date the person picks from the platform's calendar; kept as
/// `YYYY-MM-DD`, which the core checks.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final Msg label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(value ?? '') ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1950),
      lastDate: DateTime(now.year + 10),
    );
    if (picked == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    onChanged('${picked.year}-${two(picked.month)}-${two(picked.day)}');
  }

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: context.t(label),
      enabled: enabled,
      suffixIcon: value == null || !enabled
          ? null
          : IconButton(
              tooltip: context.t(HrAccess.cancel),
              icon: const Icon(LucideIcons.x),
              onPressed: () => onChanged(null),
            ),
    ),
    child: InkWell(
      onTap: enabled ? () => _pick(context) : null,
      child: Text(value ?? context.t(HrRecords.dateHint)),
    ),
  );
}

/// A choice among the server's words, shown in the member's language.
class ChoiceField extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.name,
    required this.onChanged,
    this.enabled = true,
  });

  final Msg label;
  final String? value;
  final List<String?> options;
  final Msg Function(String? v) name;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String?>(
    initialValue: value,
    // Long labels (French ones) fit a phone's width instead of overflowing.
    isExpanded: true,
    decoration: InputDecoration(labelText: context.t(label)),
    items: [for (final o in options) DropdownMenuItem(value: o, child: Text(context.t(name(o))))],
    onChanged: enabled ? onChanged : null,
  );
}

// ------------------------------------------------------------------ people

class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final t = DutivaTokens.of(context);
      final shown = w.people
          .where((p) => p.name.toLowerCase().contains(_query.toLowerCase()))
          .toList();
      final count = w.people.length;
      return HrPage(
        title: context.t(HrCommon.peopleTitle),
        children: [
          if (w.writes)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('add-person'),
                onPressed: () => _open(context, null),
                icon: const Icon(LucideIcons.userPlus),
                label: Text(context.t(HrRecords.addPerson)),
              ),
            )
          else
            Quiet(context.t(HrAccess.readOnly)),
          const SizedBox(height: Space.md),
          if (count == 0)
            HrCard(children: [Quiet(context.t(HrCommon.peopleEmpty))])
          else ...[
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(LucideIcons.search),
                labelText: context.t(HrRecords.search),
              ),
              onChanged: (q) => setState(() => _query = q),
            ),
            const SizedBox(height: Space.sm),
            Quiet(
              context.tf(plural(count, HrRecords.peopleCount, HrRecords.peopleCountOther), {
                'n': '$count',
              }),
            ),
            const SizedBox(height: Space.sm),
            HrCard(
              children: [
                for (final p in shown)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.name),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            if (p.title != null) p.title!,
                            context.t(_personStatus(p.status)),
                          ].join(' · '),
                          style: TextStyle(color: t.text2),
                        ),
                        SyncLine(pending: p.pendingSync, error: p.syncError),
                      ],
                    ),
                    trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                    onTap: () => _open(context, p),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );

  void _open(BuildContext context, HrPerson? p) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PersonForm(workspace: widget.workspace, person: p),
    ),
  );
}

class PersonForm extends StatefulWidget {
  const PersonForm({super.key, required this.workspace, this.person});
  final Workspace workspace;
  final HrPerson? person;

  @override
  State<PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<PersonForm> {
  late final _name = TextEditingController(text: widget.person?.name);
  late final _title = TextEditingController(text: widget.person?.title);
  late final _email = TextEditingController(text: widget.person?.email);
  late final _phone = TextEditingController(text: widget.person?.phone);
  late final _department = TextEditingController(text: widget.person?.department);
  late String? _employment = widget.person?.employmentType;
  late String _jurisdiction = widget.person?.jurisdiction ?? 'Ontario';
  late String _status = widget.person?.status ?? 'active';
  late String? _start = widget.person?.startDate;
  late String? _probation = widget.person?.probationEndDate;
  late String? _end = widget.person?.terminationDate;
  late String? _manager = widget.person?.managerId;
  // Who may manage this person, from the core; null until read.
  List<HrPerson>? _managers;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    widget.workspace.core
        .managerChoices(widget.person?.id ?? '')
        .then((m) {
          if (mounted) setState(() => _managers = m);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _managers = const []);
        });
  }

  /// The manager's name: a choice, or anyone on the team (one no longer
  /// offered, kept as it is).
  Msg _managerName(String? id) {
    if (id == null) return HrRecords.managerUnset;
    final all = [...?_managers, ...widget.workspace.people];
    final name = all.where((p) => p.id == id).firstOrNull?.name ?? '—';
    return Msg(name, name);
  }

  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _title, _email, _phone, _department]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final p = widget.person;
    try {
      await widget.workspace.savePerson(
        HrPerson(
          id: p?.id ?? '',
          name: _name.text,
          title: _text(_title),
          email: _text(_email),
          phone: _text(_phone),
          department: _text(_department),
          employmentType: _employment,
          jurisdiction: _jurisdiction,
          startDate: _start,
          probationEndDate: _probation,
          terminationDate: _end,
          status: _status,
          managerId: _manager,
          createdAt: p?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final writes = widget.workspace.writes;
    final p = widget.person;
    Widget field(Msg label, TextEditingController c, {TextInputType? type, Key? key}) => Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: TextField(
        key: key,
        controller: c,
        enabled: writes,
        keyboardType: type,
        decoration: InputDecoration(labelText: context.t(label)),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(p?.name ?? context.t(HrRecords.addPerson))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                if (p != null) ...[
                  SyncLine(pending: p.pendingSync, error: p.syncError),
                  PersonRecords(workspace: widget.workspace, personId: p.id),
                ],
                if (!writes) Quiet(context.t(HrAccess.readOnly)),
                const SizedBox(height: Space.sm),
                field(HrRecords.name, _name, key: const ValueKey('person-name')),
                field(HrRecords.jobTitle, _title),
                field(HrRecords.email, _email, type: TextInputType.emailAddress),
                field(HrRecords.phone, _phone, type: TextInputType.phone),
                field(HrRecords.department, _department),
                ChoiceField(
                  label: HrRecords.employmentType,
                  value: _employment,
                  options: const [null, 'full_time', 'part_time', 'contract', 'intern'],
                  name: (v) => v == null ? const Msg('—', '—') : _employmentName(v),
                  onChanged: (v) => setState(() => _employment = v),
                  enabled: writes,
                ),
                const SizedBox(height: Space.md),
                ChoiceField(
                  label: HrRecords.jurisdiction,
                  value: _jurisdiction,
                  options: _jurisdictions,
                  name: (v) => _jurisdictionName(v!),
                  onChanged: (v) => setState(() => _jurisdiction = v!),
                  enabled: writes,
                ),
                const SizedBox(height: Space.md),
                ChoiceField(
                  label: HrRecords.status,
                  value: _status,
                  options: const ['active', 'on_leave', 'terminated'],
                  name: (v) => _personStatus(v!),
                  onChanged: (v) => setState(() => _status = v!),
                  enabled: writes,
                ),
                const SizedBox(height: Space.md),
                DateField(
                  label: HrRecords.startDate,
                  value: _start,
                  onChanged: (v) => setState(() => _start = v),
                  enabled: writes,
                ),
                const SizedBox(height: Space.md),
                DateField(
                  label: HrRecords.probationEnd,
                  value: _probation,
                  onChanged: (v) => setState(() => _probation = v),
                  enabled: writes,
                ),
                const SizedBox(height: Space.md),
                DateField(
                  label: HrRecords.terminationDate,
                  value: _end,
                  onChanged: (v) => setState(() => _end = v),
                  enabled: writes,
                ),
                const SizedBox(height: Space.md),
                if (_managers case final managers?)
                  ChoiceField(
                    key: const ValueKey('person-manager'),
                    label: HrRecords.manager,
                    value: _manager,
                    options: [
                      null,
                      for (final m in managers) m.id,
                      if (_manager != null && !managers.any((m) => m.id == _manager)) _manager,
                    ],
                    name: _managerName,
                    onChanged: (v) => setState(() => _manager = v),
                    enabled: writes,
                  ),
                if (_error != null) FormError(context.t(_error!)),
                if (writes) ...[
                  const SizedBox(height: Space.lg),
                  FilledButton(
                    key: const ValueKey('save-person'),
                    onPressed: _busy ? null : _save,
                    child: Text(context.t(HrAccess.save)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- cases

class CasesScreen extends StatelessWidget {
  const CasesScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      final open = workspace.cases.where((c) => c.status != 'resolved').length;
      return HrPage(
        title: context.t(HrCommon.casesTitle),
        children: [
          if (workspace.writes)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('open-case'),
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => CaseForm(workspace: workspace))),
                icon: const Icon(LucideIcons.folderPlus),
                label: Text(context.t(HrRecords.openCase)),
              ),
            )
          else
            Quiet(context.t(HrAccess.readOnly)),
          const SizedBox(height: Space.md),
          if (workspace.cases.isEmpty)
            HrCard(children: [Quiet(context.t(HrCommon.casesEmpty))])
          else ...[
            Quiet(
              context.tf(plural(open, HrRecords.openCount, HrRecords.openCountOther), {
                'n': '$open',
              }),
            ),
            const SizedBox(height: Space.sm),
            HrCard(
              children: [
                for (final c in workspace.cases)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.title),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            context.t(_caseType(c.caseType)),
                            context.t(_caseStatus(c.status)),
                            if (workspace.person(c.employeeId) case final p?) p.name,
                            if (c.dueDate != null) '${context.t(HrRecords.dueDate)} ${c.dueDate}',
                          ].join(' · '),
                          style: TextStyle(color: t.text2),
                        ),
                        SyncLine(pending: c.pendingSync, error: c.syncError),
                      ],
                    ),
                    trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CaseScreen(workspace: workspace, caseId: c.id),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );
}

class CaseForm extends StatefulWidget {
  const CaseForm({super.key, required this.workspace, this.existing});
  final Workspace workspace;
  final HrCase? existing;

  @override
  State<CaseForm> createState() => _CaseFormState();
}

class _CaseFormState extends State<CaseForm> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late String _type = widget.existing?.caseType ?? 'Performance';
  late String _status = widget.existing?.status ?? 'open';
  late String _jurisdiction = widget.existing?.jurisdiction ?? 'Ontario';
  late String? _person = widget.existing?.employeeId;
  late String? _due = widget.existing?.dueDate;
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final e = widget.existing;
    try {
      await widget.workspace.saveCase(
        HrCase(
          id: e?.id ?? '',
          title: _title.text,
          caseType: _type,
          employeeId: _person,
          jurisdiction: _jurisdiction,
          status: _status,
          dueDate: _due,
          createdAt: e?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = widget.workspace.people;
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing?.title ?? context.t(HrRecords.openCase))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                Quiet(context.t(HrRecords.careNote)),
                const SizedBox(height: Space.md),
                TextField(
                  key: const ValueKey('case-title'),
                  controller: _title,
                  decoration: InputDecoration(labelText: context.t(HrRecords.caseTitle)),
                ),
                const SizedBox(height: Space.md),
                ChoiceField(
                  label: HrRecords.caseType,
                  value: _type,
                  options: const ['Performance', 'Accommodation', 'Onboarding', 'Termination'],
                  name: (v) => _caseType(v!),
                  onChanged: (v) => setState(() => _type = v!),
                ),
                const SizedBox(height: Space.md),
                ChoiceField(
                  label: HrRecords.about,
                  value: _person,
                  options: [null, for (final p in people) p.id],
                  name: (v) => v == null
                      ? HrRecords.nobody
                      : Msg(
                          widget.workspace.person(v)?.name ?? '',
                          widget.workspace.person(v)?.name ?? '',
                        ),
                  onChanged: (v) => setState(() => _person = v),
                ),
                const SizedBox(height: Space.md),
                ChoiceField(
                  label: HrRecords.jurisdiction,
                  value: _jurisdiction,
                  options: _jurisdictions,
                  name: (v) => _jurisdictionName(v!),
                  onChanged: (v) => setState(() => _jurisdiction = v!),
                ),
                const SizedBox(height: Space.md),
                ChoiceField(
                  label: HrRecords.status,
                  value: _status,
                  options: const ['open', 'in_review', 'resolved'],
                  name: (v) => _caseStatus(v!),
                  onChanged: (v) => setState(() => _status = v!),
                ),
                const SizedBox(height: Space.md),
                DateField(
                  label: HrRecords.dueDate,
                  value: _due,
                  onChanged: (v) => setState(() => _due = v),
                ),
                if (_error != null) FormError(context.t(_error!)),
                const SizedBox(height: Space.lg),
                FilledButton(
                  key: const ValueKey('save-case'),
                  onPressed: _busy ? null : _save,
                  child: Text(context.t(HrAccess.save)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CaseScreen extends StatefulWidget {
  const CaseScreen({super.key, required this.workspace, required this.caseId});
  final Workspace workspace;
  final String caseId;

  @override
  State<CaseScreen> createState() => _CaseScreenState();
}

class _CaseScreenState extends State<CaseScreen> {
  final _note = TextEditingController();
  List<HrCaseNote> _notes = const [];
  Msg? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final notes = await widget.workspace.caseNotes(widget.caseId);
    if (mounted) setState(() => _notes = notes);
  }

  Future<void> _add() async {
    setState(() => _error = null);
    try {
      await widget.workspace.addCaseNote(widget.caseId, _note.text);
      Feel.commit();
      _note.clear();
      await _reload();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final c = w.cases.where((x) => x.id == widget.caseId).firstOrNull;
      final t = DutivaTokens.of(context);
      if (c == null) return const Scaffold();
      return Scaffold(
        appBar: AppBar(
          title: Text(c.title),
          actions: [
            if (w.writes)
              IconButton(
                tooltip: context.t(HrRecords.editPerson),
                icon: const Icon(LucideIcons.pencil),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CaseForm(workspace: w, existing: c),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(Space.lg),
                children: [
                  HrCard(
                    care: true,
                    children: [
                      Text(
                        [
                          context.t(_caseType(c.caseType)),
                          context.t(_caseStatus(c.status)),
                          context.t(_jurisdictionName(c.jurisdiction)),
                        ].join(' · '),
                      ),
                      if (w.person(c.employeeId) case final p?) ...[
                        const SizedBox(height: Space.xs),
                        Text(
                          '${context.t(HrRecords.about)}: ${p.name}',
                          style: TextStyle(color: t.text2),
                        ),
                      ],
                      if (c.dueDate != null)
                        Text(
                          '${context.t(HrRecords.dueDate)} ${c.dueDate}',
                          style: TextStyle(color: t.text2),
                        ),
                      SyncLine(pending: c.pendingSync, error: c.syncError),
                    ],
                  ),
                  HrCard(
                    title: context.t(HrRecords.notes),
                    children: [
                      if (_notes.isEmpty) Quiet(context.t(HrRecords.noNotes)),
                      for (final n in _notes)
                        Padding(
                          padding: const EdgeInsets.only(bottom: Space.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(n.body),
                              if (n.createdAt != null)
                                Text(
                                  n.createdAt!.substring(0, 10),
                                  style: TextStyle(color: t.text3, fontSize: 13),
                                ),
                              SyncLine(pending: n.pendingSync, error: n.syncError),
                            ],
                          ),
                        ),
                      if (w.writes) ...[
                        Quiet(context.t(HrRecords.careNote)),
                        const SizedBox(height: Space.sm),
                        TextField(
                          key: const ValueKey('note'),
                          controller: _note,
                          minLines: 2,
                          maxLines: 6,
                          decoration: InputDecoration(
                            labelText: context.t(HrRecords.addNote),
                            hintText: context.t(HrRecords.notePlaceholder),
                          ),
                        ),
                        if (_error != null) FormError(context.t(_error!)),
                        const SizedBox(height: Space.sm),
                        FilledButton(
                          key: const ValueKey('add-note'),
                          onPressed: _add,
                          child: Text(context.t(HrRecords.addNote)),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
